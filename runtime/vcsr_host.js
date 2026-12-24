// vcsr_host.js — the browser side of vcsr's DOM ABI (runtime/vcsr_host.h).
//
// OWNED BY vcsr: `vcsr wasm` rewrites this file next to core.wasm on every
// build, so the imports a module needs and the JS that provides them can't
// drift apart. Put your page's own code in app.js, which imports boot() from
// here (vcsr writes a default app.js once and never overwrites it).
//
// The wasm module owns no DOM: it asks the host to parse its template skeletons
// once, clone them, and patch the slot nodes it holds by integer handle. DOM
// nodes cross the boundary as indices into H; strings as (ptr, len) into the
// module's linear memory. A handle keeps its node (and the tree the node is in)
// alive until the module gives it back with host_free.

// ignoreBOM: a string that starts with U+FEFF keeps it (the default drops it)
const td = new TextDecoder('utf-8', { ignoreBOM: true });
const te = new TextEncoder();

// nthComment returns the k-th comment child of `el` — a slot anchor (`<!---->`).
function nthComment(el, k) {
  let seen = 0;
  for (const n of el.childNodes) {
    if (n.nodeType === Node.COMMENT_NODE && seen++ === k) return n;
  }
  throw new Error(`vcsr: anchor ${k} not found in <${el.localName}>`);
}

// The value a two-way binding gave each <select>. A select can only hold the
// value of an option it has, so when a row adds or takes an <option> it is given
// its value again (and shows nothing while no option has it).
const chosen = new WeakMap();
function reselect(node, parent) {
  if (node.localName !== 'option' && node.localName !== 'optgroup') return;
  const s = parent.closest('select');
  if (s && chosen.has(s)) s.value = chosen.get(s);
}

// node handles the modules on this page hold right now (see stats)
let live = 0;

// stats reports what the host is holding for the wasm side, so a check can tell
// that a view that went away gave back every handle it took:
//   (await import('./vcsr_host.js')).stats().handles
export function stats() { return { handles: live }; }

export async function boot(wasmUrl = './core.wasm') {
  let exp = null;
  let dispatch, inputPtr, dispatchInput;   // the module's callbacks (host_init)
  const mem = () => exp.memory;
  const rd = (p, l) => td.decode(new Uint8Array(mem().buffer, p, l));

  const T = [];                          // parsed skeletons: int -> the node holding the root
  const H = [];                          // handle table: int -> DOM node
  const free = [];                       // handles given back, reused first
  const ref = (o) => {
    live++;
    if (free.length) { const h = free.pop(); H[h] = o; return h; }
    H.push(o); return H.length - 1;
  };
  const unref = (h) => {
    if (H[h] == null) throw new Error(`vcsr: node handle ${h} given back twice`);
    H[h] = null; free.push(h); live--;
  };

  const env = {
    // the module's callback entry points arrive as function-table indices
    host_init(d, ip, di) {
      const t = exp.__indirect_function_table;
      dispatch = t.get(d); inputPtr = t.get(ip); dispatchInput = t.get(di);
    },
    // templates: the host's HTML parser builds each skeleton once (the module
    // registers a skeleton once, and keeps it for as long as it runs)
    // A row whose root is SVG or MathML is parsed inside <svg> / <math> (`wrap`):
    // on its own, `<circle>` would be an unknown HTML element.
    host_register_template(p, l, wp, wl) {
      const t = document.createElement('template');
      const html = rd(p, l).trim(), wrap = rd(wp, wl);
      t.innerHTML = wrap ? `<${wrap}>${html}</${wrap}>` : html;
      T.push(wrap ? t.content.firstElementChild : t.content);   // what holds the root
      return T.length - 1;
    },
    host_clone(t) { return ref(T[t].firstElementChild.cloneNode(true)); },
    // walk element children by the integer path (DOM .children is element-only)
    host_slot_at(root, pathPtr, n) {
      const dv = new DataView(mem().buffer);
      let cur = H[root];
      for (let k = 0; k < n; k++) cur = cur.children[dv.getInt32(pathPtr + k * 4, true)];
      return ref(cur);
    },
    // anchors: the k-th comment child of a node, or a text node placed before it
    host_anchor_at(h, k) { return ref(nthComment(H[h], k)); },
    host_anchor_text(h, k) {
      const a = nthComment(H[h], k);
      const t = document.createTextNode('');
      a.parentNode.insertBefore(t, a);
      return ref(t);
    },
    // patches (textContent on an anchor comment sets its data)
    host_set_text(h, p, l) { H[h].textContent = rd(p, l); },
    host_set_attr(h, np, nl, vp, vl) { H[h].setAttribute(rd(np, nl), rd(vp, vl)); },
    host_set_value(h, p, l) {
      const n = H[h], v = rd(p, l);
      if (n.localName === 'select') chosen.set(n, v);
      n.value = v;
    },
    host_toggle_class(h, np, nl, on) { H[h].classList.toggle(rd(np, nl), on !== 0); },
    host_add_style(p, l) {
      const s = document.createElement('style');
      s.textContent = rd(p, l);
      document.head.appendChild(s);
    },
    // events: the module is called back with the listener it registered (an id
    // and its generation; the module ignores one it has freed, so a listener
    // on a node that left the page is harmless); default actions are left alone
    host_on(h, ep, el, id, gen) { H[h].addEventListener(rd(ep, el), () => dispatch(id, gen)); },
    host_on_input(h, id, gen) {
      H[h].addEventListener('input', (e) => {
        const b = te.encode(e.target.value ?? '');
        const p = inputPtr(b.length);
        new Uint8Array(mem().buffer).set(b, p);
        dispatchInput(id, gen, p, b.length);
      });
    },
    // rows: place a node right before an anchor, in the anchor's parent. A node
    // that is on the page already is MOVED where the browser can do that, so it
    // keeps its focus, selection and running animations (insertBefore takes the
    // node out and puts it back, which resets them).
    host_insert_before(h, a) {
      const n = H[h], at = H[a], par = at.parentNode;
      if (par.moveBefore && n.isConnected && par.isConnected) par.moveBefore(n, at);
      else par.insertBefore(n, at);
      reselect(n, par);
    },
    host_remove(h) {   // a no-op for a node that has no parent
      const n = H[h], par = n.parentNode;
      n.remove();
      if (par) reselect(n, par);
    },
    // give handles back: the nodes are the browser's to collect from here on
    host_free(h) { unref(h); },
    host_free_all(p, n) {
      const dv = new DataView(mem().buffer);
      for (let k = 0; k < n; k++) unref(dv.getInt32(p + k * 4, true));
    },
    host_mount(root, sp, sl) {
      const sel = rd(sp, sl);
      const host = document.querySelector(sel);
      if (!host) throw new Error(`vcsr: mount target ${sel} not found`);
      host.appendChild(H[root]);
    },
  };

  // V's libc imports a WASI surface; a page has none, so stub it (stdout goes
  // to the console, randomness to crypto, everything else is a no-op).
  const OK = 0;
  const wasi = new Proxy({
    proc_exit: (c) => { throw new Error('vcsr: wasm called proc_exit(' + c + ')'); },
    fd_write: (fd, iovs, n, nwritten) => {
      const dv = new DataView(mem().buffer);
      let total = 0;
      for (let i = 0; i < n; i++) {
        const p = dv.getUint32(iovs + i * 8, true), l = dv.getUint32(iovs + i * 8 + 4, true);
        (fd === 2 ? console.error : console.log)('[wasm]', rd(p, l));
        total += l;
      }
      dv.setUint32(nwritten, total, true);
      return OK;
    },
    random_get: (p, l) => { crypto.getRandomValues(new Uint8Array(mem().buffer, p, l)); return OK; },
  }, { get: (t, k) => (k in t ? t[k] : () => OK) });

  const root = document.documentElement;
  try {
    const imports = { env, wasi_snapshot_preview1: wasi };
    const res = fetch(wasmUrl);
    let instance;
    try {
      ({ instance } = await WebAssembly.instantiateStreaming(res, imports));
    } catch (e) {
      // a server without `Content-Type: application/wasm` (e.g. python -m http.server
      // on some systems) can't stream; fall back to a buffered compile
      if (!(e instanceof TypeError)) throw e;
      ({ instance } = await WebAssembly.instantiate(await (await fetch(wasmUrl)).arrayBuffer(), imports));
    }
    exp = instance.exports;
    exp._initialize();   // reactor: run libc constructors
    exp._vinit(0, 0);    // V: initialize globals (a reactor never runs main)
    exp.boot();          // the module's entry: build + mount the root view
    root.setAttribute('data-vcsr', 'mounted');
    return exp;
  } catch (e) {
    root.setAttribute('data-vcsr-error', String(e));
    console.error(e);
    throw e;
  }
}
