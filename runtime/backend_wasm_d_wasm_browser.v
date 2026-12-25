// The WASM rendering backend (compiled with -d wasm_browser).
//
// The browser-real counterpart of backend_native_notd_wasm_browser.v: the same
// DOM primitives the bindings are written over (bind.v), but the HOST owns the
// DOM and the template. The V side holds only integer node HANDLES (in arrays)
// and the reactive logic — NO string-keyed maps and NO V template parser, both
// of which fail on wasm (see docs/WASM-PATHS-ANALYSIS.md §2.1). Every DOM
// mutation is an imported (ptr,len)/(handle) FFI call; events come back through
// vcsr_dispatch / vcsr_dispatch_input, which host_init hands the host as
// function pointers (indices into the exported indirect function table, see
// init_host). Build with -gc none -enable-globals and clang -I <repo>/runtime
// (for vcsr_host.h).
module runtime

import vcsr

#include "vcsr_host.h"

// --- host DOM ABI (imports; see vcsr_host.h) --------------------------------
fn C.host_register_template(html &u8, len int, wrap &u8, wl int) int
fn C.host_clone(tpl int) int
fn C.host_slot_at(root int, path voidptr, n int) int
fn C.host_anchor_at(node int, k int) int
fn C.host_anchor_text(node int, k int) int
fn C.host_set_text(node int, ptr &u8, len int)
fn C.host_set_attr(node int, np &u8, nl int, vp &u8, vl int)
fn C.host_set_flag(node int, np &u8, nl int, on int)
fn C.host_set_value(node int, ptr &u8, len int, name &u8, nl int, how int)
fn C.host_typed(node int) int
fn C.host_toggle_class(node int, np &u8, nl int, on int)
fn C.host_add_style(css &u8, len int)
fn C.host_on(node int, ev &u8, el int, mods &u8, ml int, keys &u8, kl int, id int, gen int)
fn C.host_on_input(node int, id int, gen int)
fn C.host_event_text(what int) int
fn C.host_event_flags() int
fn C.host_insert_before(node int, anchor int)
fn C.host_remove(node int)
fn C.host_free(node int)
fn C.host_free_all(nodes voidptr, n int)
fn C.host_mount(root int, sel &u8, len int)
fn C.host_init(dispatch voidptr, input_ptr voidptr, dispatch_input voidptr)

// NodeRef is how the bindings hold a DOM node: here a handle, an index into
// the host's node table (the native backend holds a `&Node`).
pub type NodeRef = int

// mount_view appends the cloned root into document.querySelector(sel) (the wasm
// app's mount step; App is native-only, so the wasm entry calls this directly).
pub fn mount_view(v View, sel string) {
	C.host_mount(v.root, sel.str, sel.len)
}

// --- the DOM primitives (see bind.v) -----------------------------------------

// materialize clones the skeleton (the host parses it — the V parser can't run
// on wasm) and resolves each slot's node handle by walking the element-child
// path host-side.
fn materialize(t Template) (NodeRef, []NodeRef) {
	init_host()
	if add_style(t.css) {
		C.host_add_style(t.css.str, t.css.len)
	}
	root := C.host_clone(template_handle(t))
	mut slots := []NodeRef{cap: t.slots.len}
	for d in t.slots {
		mut h := C.host_slot_at(root, d.path.data, d.path.len)
		if d.anchor >= 0 {
			// the element at `path` only leads to the anchor: give its handle
			// back. An anchored text slot patches a fresh text node at its anchor.
			el := h
			h = if d.kind == .text {
				C.host_anchor_text(el, d.anchor)
			} else {
				C.host_anchor_at(el, d.anchor)
			}
			C.host_free(el)
		}
		slots << h
	}
	vcsr_live_handles += 1 + slots.len
	return root, slots
}

// Registered is a skeleton the host has parsed, named by where its text is and
// what it was parsed inside: the C compiler merges equal literals, so an HTML
// row and an SVG row with the same markup have their text in one place.
struct Registered {
	html   voidptr
	wrap   string
	handle int
}

__global (
	vcsr_templates []Registered
)

// template_handle registers the skeleton with the host once: a list makes a
// row per item out of the same Template, and the host should parse it once.
// A Template is a const of the generated code, so the address of its text
// (with its wrap) names it: no string-keyed map on wasm.
fn template_handle(t Template) int {
	for r in vcsr_templates {
		if r.html == voidptr(t.html.str) && r.wrap == t.wrap {
			return r.handle
		}
	}
	h := C.host_register_template(t.html.str, t.html.len, t.wrap.str, t.wrap.len)
	vcsr_templates << Registered{
		html:   voidptr(t.html.str)
		wrap:   t.wrap
		handle: h
	}
	return h
}

fn dom_release(n NodeRef) {
	C.host_free(n)
	vcsr_live_handles--
}

fn dom_release_all(ns []NodeRef) {
	if ns.len > 0 {
		C.host_free_all(ns.data, ns.len)
		vcsr_live_handles -= ns.len
	}
}

fn dom_set_text(n NodeRef, s string) {
	C.host_set_text(n, s.str, s.len)
}

fn dom_set_attr(n NodeRef, name string, v string) {
	C.host_set_attr(n, name.str, name.len, v.str, v.len)
}

// dom_set_flag is a boolean attribute: there, or not.
fn dom_set_flag(n NodeRef, name string, on bool) {
	C.host_set_flag(n, name.str, name.len, if on { 1 } else { 0 })
}

// dom_set_value gives a form field what a binding makes it hold: `text`, which `name` says
// too if it is not ''. `how` is the bits of bind.v.
fn dom_set_value(n NodeRef, text string, name string, how int) {
	C.host_set_value(n, text.str, text.len, name.str, name.len, how)
}

// dom_typed is the text in a field while handlers run for what the user types in it.
fn dom_typed(n NodeRef) ?string {
	len := C.host_typed(n)
	if len < 0 {
		return none
	}
	return sent(len)
}

fn dom_toggle_class(n NodeRef, name string, on bool) {
	C.host_toggle_class(n, name.str, name.len, if on { 1 } else { 0 })
}

// dom_on is addEventListener: the host calls vcsr_dispatch(id, gen) back when
// `event` fires on the node, after applying the modifiers.
fn dom_on(n NodeRef, event string, mods string, keys string, id int, gen int) {
	C.host_on(n, event.str, event.len, mods.str, mods.len, keys.str, keys.len, id, gen)
}

// dom_on_input makes the host call vcsr_dispatch_input(id, gen, …) with what the
// field holds on its `input` event.
fn dom_on_input(n NodeRef, id int, gen int) {
	C.host_on_input(n, id, gen)
}

// dom_insert_before places the node right before `anchor`, in the anchor's
// parent, moving it there if it is in a tree already.
fn dom_insert_before(n NodeRef, anchor NodeRef) {
	C.host_insert_before(n, anchor)
}

// dom_remove takes the node out of its parent (a no-op if it has none).
fn dom_remove(n NodeRef) {
	C.host_remove(n)
}

// --- event dispatch: host → wasm callbacks via integer indices --------------

// The host calls back into the module through three entry points. They are
// handed over as FUNCTION POINTERS (on wasm32: indices into the exported
// indirect function table), not looked up as named exports: V v3 drops — or
// emits only under a mangled C name — the `@[export]` fns of an imported module
// (the runtime is `vcsr.runtime` in any app outside the vcsr tree), and taking
// their address is also what keeps them alive through V's dead-code pass.
fn init_host() {
	if vcsr_host_ready {
		return
	}
	vcsr_host_ready = true
	C.host_init(voidptr(vcsr_dispatch), voidptr(vcsr_input_ptr), voidptr(vcsr_dispatch_input))
}

__global (
	vcsr_host_ready bool
	vcsr_input_buf  []u8
)

// vcsr_dispatch is the host's entry point when a registered DOM event fires.
pub fn vcsr_dispatch(id int, gen int) {
	run_listener(id, gen)
}

// vcsr_input_ptr returns a scratch buffer (≥ need bytes) the host writes a new
// two-way value into before calling vcsr_dispatch_input.
pub fn vcsr_input_ptr(need int) int {
	if vcsr_input_buf.len < need {
		vcsr_input_buf = []u8{len: need}
	}
	return int(u64(vcsr_input_buf.data))
}

// vcsr_dispatch_input is the host's entry point on a two-way input event: it reads
// the new value (written at ptr,len) and runs the registered writer. The value is
// COPIED out of the scratch buffer, which the next text from the host overwrites.
pub fn vcsr_dispatch_input(id int, gen int, ptr &u8, len int) {
	run_input_listener(id, gen, unsafe { ptr.vstring_with_len(len) }.clone())
}

// event is the event whose handler is running: `$event` in a template.
pub fn event() vcsr.DomEvent {
	flags := C.host_event_flags()
	return vcsr.DomEvent{
		name:    event_text(0)
		value:   event_text(1)
		key:     event_text(2)
		checked: flags & 1 != 0
		ctrl:    flags & 2 != 0
		shift:   flags & 4 != 0
		alt:     flags & 8 != 0
		meta:    flags & 16 != 0
	}
}

// event_text is one of the texts of the event (see host_event_text).
fn event_text(what int) string {
	return sent(C.host_event_text(what))
}

// sent is the text of `n` bytes that the host has just written, copied like the value of an
// input event.
fn sent(n int) string {
	return unsafe { (&u8(vcsr_input_buf.data)).vstring_with_len(n) }.clone()
}
