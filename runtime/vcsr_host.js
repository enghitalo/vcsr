// vcsr_host.js — the browser side of vcsr's DOM ABI (runtime/vcsr_host.h).
//
// It goes with every module that vcsr compiles, so the imports a module needs and the JS that
// provides them can't drift apart: it is the app.js of `vcsr build`, which calls boot() at the
// end, and what `vcsr wasm` writes beside core.wasm, for a page of your own to import.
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

// lines gives `say` a line at a time of the bytes that a program writes, and what it leaves
// with no end of line when it is done for now.
function lines(say) {
  const text = new TextDecoder();
  let rest = '';
  return (bytes) => {
    const all = (rest + text.decode(bytes, { stream: true })).split('\n');
    rest = all.pop();
    all.forEach(say);
    if (rest) queueMicrotask(() => { if (rest) say(rest); rest = ''; });
  };
}

// A browser leads to the place that the address names (`#there`), and back to where the user was
// on a page that is loaded again. It can't when that is in the app, which comes later. Asked
// before the app is on the page, this gives what is left to do once it is.
function placeToFind() {
  const at = location.href, key = (url) => `vcsr-scroll ${url}`;
  const kept = (use) => { try { return use(sessionStorage); } catch { return null; } };   // a page may have none
  const left = kept((s) => s.getItem(key(at)));
  addEventListener('pagehide', () => kept((s) => s.setItem(key(location.href), `${scrollX} ${scrollY}`)));
  let find = () => location.replace(at), isThere = !location.hash || document.querySelector(':target');
  if (left && performance.getEntriesByType('navigation')[0]?.type !== 'navigate') {
    const [x, y] = left.split(' ');
    find = () => scrollTo({ left: x, top: y, behavior: 'instant' });
    isThere = document.documentElement.scrollHeight - innerHeight >= y;
  }
  // (the app may have sent the user on to another page)
  return () => { if (!isThere && location.href === at) find(); };
}

// urlOf is what a text says as an address, on a page that has the address `base`, or null.
const urlOf = (text, base) => { try { return new URL(text, base); } catch { return null; } };

// The boolean attributes that only say how an element starts: what it is now is a
// property.
const LIVE_FLAGS = new Set(['checked', 'selected', 'muted', 'indeterminate']);
// The types of a field that is filled in a part at a time.
const MOMENTS = new Set(['date', 'month', 'week', 'time', 'datetime-local']);
// What a form field can hold depends on these attributes of its own.
const LIMITS = new Set(['type', 'min', 'max', 'step']);
// What `$event.value` is read from (an <li> has a `value` too, and it is a number).
const WITH_VALUE = 'input, select, textarea, button, option';

// node handles the modules on this page hold right now, and the most they ever held
// (see stats)
let live = 0, most = 0;

// stats reports what the host is holding for the wasm side, so a check can tell
// that a view that went away gave back every handle it took, and that they are used
// again:
//   (await import(document.querySelector('script[type=module]').src)).stats().handles
export function stats() { return { handles: live, table: most }; }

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
    most++;
    H.push(o); return H.length - 1;
  };
  const unref = (h) => {
    if (H[h] == null) throw new Error(`vcsr: node handle ${h} given back twice`);
    H[h] = null; free.push(h); live--;
  };

  // the event whose handler is running, which is what `$event` reads; and, even if other
  // events fire meanwhile, the field the user is typing in and what they clicked
  let now = null, typing = null, clicked = null;
  const during = (e, call) => {
    const outer = [now, typing, clicked];
    now = e;
    // (a field with parts says `change` after each of them too)
    if (e.type === 'input' || (e.type === 'change' && MOMENTS.has(e.target.type))) typing = e.target;
    if (e.type === 'click') clicked = e.target;
    try { call(); } finally { [now, typing, clicked] = outer; }
  };
  // a text for the module: written where it says, for it to copy
  const send = (s) => {
    const b = te.encode(s), p = inputPtr(b.length);
    new Uint8Array(mem().buffer).set(b, p);
    return [p, b.length];
  };

  // What the bindings gave each form field: `value` by :value, and `bind` by @bind. A
  // <select> can only hold the value of an option it has, a radio button is on while the
  // value is its own, and a range stays between its min and max: when one of those changes,
  // the field is given its value again (a <select> shows nothing while no option has it).
  const given = new WeakMap();
  const isBox = (n) => n.type === 'checkbox' || n.type === 'radio';
  // whether what a field or an option holds stands for `v`: a number has several texts
  const says = (n, v) => n.value === v.text || (v.name !== '' && n.value === v.name)
    || ((v.number || n.type === 'number') && Number(n.value) === Number(v.text));
  const put = (n, v) => {
    if (n.localName === 'select') {
      // of two options that say it, the one that is chosen
      if (n.selectedIndex < 0 || !says(n, v)) n.selectedIndex = [...n.options].findIndex((o) => says(o, v));
      return;
    }
    // the text cursor keeps what it has after it
    const rest = n === typing && n.selectionEnd != null ? n.value.length - n.selectionEnd : -1;
    n.value = v.text;
    if (rest < 0) return;
    const at = Math.max(0, n.value.length - rest);
    n.setSelectionRange(at, at);
  };
  const show = (n) => {
    const { value, bind } = given.get(n);
    if (value && isBox(n)) n.value = value.text;   // only the name of a choice
    else if (value) put(n, value);
    if (bind && isBox(n)) n.checked = n.type === 'checkbox' ? bind.text === 'true' : says(n, bind);
    else if (bind) put(n, bind);
  };

  // The fields that the user has typed in and not left yet, whose signal has what they
  // typed: the text stays as they typed it (`1.`, `2.50`, half a date). When they are done
  // with it, one that says something else than the signal (`2.5` to an int) is corrected: on
  // `change`, or on `blur` for a date, which says `change` after each part.
  const kept = new WeakSet();
  const keep = (n) => {
    if (kept.has(n)) return;
    kept.add(n);
    const done = () => {
      const { value, bind } = given.get(n);
      if (!says(n, bind ?? value)) show(n);
    };
    const change = () => { if (!MOMENTS.has(n.type)) done(); };
    n.addEventListener('change', change);
    n.addEventListener('blur', () => {
      kept.delete(n);
      n.removeEventListener('change', change);
      if (MOMENTS.has(n.type)) done();
    }, { once: true });
  };
  const showAgain = (n) => { if (given.has(n) && !(kept.has(n) && n.type !== 'range')) show(n); };

  // When the options of a <select> change, it is given its value again: once, after all of
  // them did (a list of thousands would take seconds otherwise).
  const changed = new Set();
  const optionsChanged = (select) => {
    if (!given.has(select)) return;
    if (changed.size === 0) queueMicrotask(() => { changed.forEach(show); changed.clear(); });
    changed.add(select);
  };

  // The browser turns a box before the `click` handlers run, and says so with `input` after
  // them. In between, the signal still has the value from before, and giving the box that one
  // again would undo the click: it waits. When the click is over, a box that was written to
  // meanwhile shows what it was given last, also if a handler prevented the click (the
  // browser puts the box back then, and the others of its group, whatever was written).
  const late = new Set();
  const waits = (n) => {
    if (!isBox(n) || clicked === null || !isBox(clicked)) return false;
    if (late.size === 0) {
      setTimeout(() => {
        for (const box of late) { Object.assign(box, given.get(box).flags); show(box); }
        late.clear();
      });
    }
    late.add(n);
    return true;
  };

  // The address, for an app that asks for it (router/page.v). `moved()` tells the app that it is
  // another, and `hasPage(path)` says if one of its routes has the path. The app is at `here`.
  // The browser may hear of that later: it takes some 200 addresses in ten seconds and leaves
  // the rest (Safari throws), and an app can have one for each step of a slider.
  let moved, hasPage, here = new URL(location.href), isNew = false, again;
  const isSame = (a, b) => a.pathname + a.search === b.pathname + b.search;
  const tell = () => {
    clearTimeout(again);
    try { history[isNew ? 'pushState' : 'replaceState'](null, '', here); } catch { /* told again */ }
    if (isSame(here, location)) isNew = false;
    else again = setTimeout(tell, 500);
  };
  const go = (to, replace) => {
    if (!replace && to.href !== here.href) isNew = true;
    here = to;
    tell();
    moved();
    // a page starts at its top, or at the place that the address names, once it is there; and
    // by then it may have sent the user on to another
    if (to.hash) queueMicrotask(() => { if (location.href === to.href) location.replace(to); });
    else if (!replace) scrollTo({ top: 0, behavior: 'instant' });
  };
  const isOurs = (to) => to.href.startsWith(`${location.origin}/`)
    && (to.pathname === here.pathname || hasPage(...send(to.pathname)));
  // a click on a link to one of the pages shows it, unless the link asks for something else
  const follow = (e) => {
    if (e.defaultPrevented || e.button || e.ctrlKey || e.shiftKey || e.altKey || e.metaKey) return;
    // what was clicked may have left the link by now
    const link = e.composedPath().find((n) => n.matches?.('a[href]'));
    if (!link || link.getAttribute('target') || link.hasAttribute('download')) return;
    const to = urlOf(link.getAttribute('href'), document.baseURI);
    // the browser goes to a place in the same page by itself
    if (!to || !isOurs(to) || (to.hash && isSame(to, location))) return;
    e.preventDefault();
    go(to, false);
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
    host_set_text(h, p, l) {
      const n = H[h];
      n.textContent = rd(p, l);
      // the text of an <option> is its value when it has no other
      const o = n.nodeType === Node.TEXT_NODE ? n.parentNode : n;
      if (o?.localName === 'option') optionsChanged(o.closest('select'));
    },
    host_set_attr(h, np, nl, vp, vl) {
      const n = H[h], name = rd(np, nl);
      n.setAttribute(name, rd(vp, vl));
      if (n.localName === 'option') optionsChanged(n.closest('select'));
      else if (LIMITS.has(name)) showAgain(n);
    },
    host_set_flag(h, np, nl, on) {
      const n = H[h], name = rd(np, nl), is = on !== 0;
      if (!LIVE_FLAGS.has(name) || !(name in n)) { n.toggleAttribute(name, is); return; }
      const before = given.get(n);
      given.set(n, { ...before, flags: { ...before?.flags, [name]: is } });
      if (!waits(n)) n[name] = is;
    },
    host_set_value(h, p, l, np, nl, how) {
      const n = H[h], v = { text: rd(p, l), name: rd(np, nl), number: (how & 2) !== 0 }, again = how & 8;
      given.set(n, { ...given.get(n), [how & 1 ? 'bind' : 'value']: v });
      if (n === typing && !isBox(n)) {
        if (how & 4 || says(n, v)) keep(n);
        else show(n);
      } else if (!(kept.has(n) && again) && !waits(n)) show(n);
    },
    host_typed(h) { return H[h] === typing ? send(String(typing.value ?? ''))[1] : -1; },
    host_toggle_class(h, np, nl, on) { H[h].classList.toggle(rd(np, nl), on !== 0); },
    host_add_style(p, l) {
      const s = document.createElement('style');
      s.textContent = rd(p, l);
      document.head.appendChild(s);
    },
    // events: the module is called back with the listener it registered (an id
    // and its generation; the module ignores one it has freed, so a listener
    // on a node that left the page is harmless). A default action is left alone
    // unless the template says `.prevent`.
    host_on(h, ep, el, mp, ml, kp, kl, id, gen) {
      const n = H[h], name = rd(ep, el);
      const mods = ml ? rd(mp, ml).split(' ') : [], keys = kl ? rd(kp, kl).split('\n') : [];
      const held = ['ctrl', 'shift', 'alt', 'meta'].filter((k) => mods.includes(k));
      const listener = (e) => {
        if (mods.includes('self') && e.target !== n) return;
        if (!held.every((k) => e[k + 'Key'])) return;
        if (keys.length) {
          const key = e.key ?? '';   // a browser that fills a form in sends keys with no name
          // the Enter that picks a word in an input method is not for the page
          if (e.isComposing || !keys.includes(key.length === 1 ? key.toLowerCase() : key)) return;
        }
        if (mods.includes('once')) n.removeEventListener(name, listener);
        if (mods.includes('prevent')) e.preventDefault();
        if (mods.includes('stop')) e.stopPropagation();
        during(e, () => dispatch(id, gen));
        // it will not get to where the links are followed
        if (hasPage && mods.includes('stop') && name === 'click') follow(e);
      };
      n.addEventListener(name, listener);
    },
    host_on_input(h, id, gen) {
      const n = H[h];
      n.addEventListener('input', (e) => {
        const [p, l] = send(n.type === 'checkbox' ? String(n.checked) : n.value ?? '');
        during(e, () => dispatchInput(id, gen, p, l));
      });
    },
    host_event_text(what) {
      return send([now?.type, now?.target?.closest?.(WITH_VALUE)?.value, now?.key][what] ?? '')[1];
    },
    host_event_flags() {
      return [now?.target?.checked, now?.ctrlKey, now?.shiftKey, now?.altKey, now?.metaKey]
        .reduce((bits, on, i) => bits | (on ? 1 << i : 0), 0);
    },
    // rows: place a node right before an anchor, in the anchor's parent. A node
    // that is on the page already is MOVED where the browser can do that, so it
    // keeps its focus, selection and running animations (insertBefore takes the
    // node out and puts it back, which resets them).
    host_insert_before(h, a) {
      const n = H[h], at = H[a], par = at.parentNode;
      if (par.moveBefore && n.isConnected && par.isConnected) par.moveBefore(n, at);
      else par.insertBefore(n, at);
      optionsChanged(par.closest('select'));
    },
    host_remove(h) {   // a no-op for a node that has no parent
      const n = H[h], par = n.parentNode;
      n.remove();
      optionsChanged(par?.closest('select'));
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
    // the address (router/)
    host_address(p, cap) {
      const b = te.encode(here.pathname + here.search);
      if (b.length <= cap) new Uint8Array(mem().buffer).set(b, p);
      return b.length;
    },
    host_visit(p, l, replace) {
      const url = rd(p, l), to = urlOf(url, here);
      if (!to || to.protocol === 'javascript:') console.error(`vcsr: "${url}" is no address to visit`);
      else if (isOurs(to)) go(to, replace !== 0);
      else location[replace ? 'replace' : 'assign'](to);
    },
    host_back() { history.back(); },
    host_follow_links(has, mv) {
      const t = exp.__indirect_function_table;
      hasPage = t.get(has); moved = t.get(mv);
      document.addEventListener('click', follow);
      addEventListener('popstate', () => {
        clearTimeout(again);
        isNew = false;
        here = new URL(location.href);
        moved();
      });
    },
  };

  // V's libc asks a WASI system for things. A page has a console, a clock and random numbers;
  // there is nothing in the environment, and the rest (files, sockets, waiting) is an error,
  // for V to say.
  const OK = 0, BADF = 8, NOSYS = 52;
  const streams = { 1: lines((s) => console.log('[wasm]', s)), 2: lines((s) => console.error('[wasm]', s)) };
  const wasi = new Proxy({
    environ_sizes_get: (count, size) => {
      const dv = new DataView(mem().buffer);
      dv.setUint32(count, 0, true);
      dv.setUint32(size, 0, true);
      return OK;
    },
    fd_prestat_get: () => BADF,   // no folder is open: libc asks for the next one until it hears so
    proc_exit: (c) => { throw new Error('vcsr: wasm called proc_exit(' + c + ')'); },
    fd_write: (fd, iovs, n, nwritten) => {
      const dv = new DataView(mem().buffer);
      let total = 0;
      for (let i = 0; i < n; i++) {
        const p = dv.getUint32(iovs + i * 8, true), l = dv.getUint32(iovs + i * 8 + 4, true);
        streams[fd]?.(new Uint8Array(mem().buffer, p, l));
        total += l;
      }
      dv.setUint32(nwritten, total, true);
      return OK;
    },
    // in nanoseconds: the time (0), or one that only goes forward. V's `rand` starts from
    // that one, so it is another each time a page opens
    clock_time_get: (id, _precision, p) => {
      const ms = id === 0 ? Date.now() : performance.timeOrigin + performance.now();
      new DataView(mem().buffer).setBigUint64(p, BigInt(Math.round(ms * 1e6)), true);
      return OK;
    },
    random_get: (p, l) => { crypto.getRandomValues(new Uint8Array(mem().buffer, p, l)); return OK; },
  }, { get: (t, k) => t[k] ?? (() => NOSYS) });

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
    const findPlace = placeToFind();
    exp.boot();          // the module's entry: build + mount the root view
    findPlace();
    root.setAttribute('data-vcsr', 'mounted');
    return exp;
  } catch (e) {
    root.setAttribute('data-vcsr-error', String(e));
    console.error(e);
    throw e;
  }
}
