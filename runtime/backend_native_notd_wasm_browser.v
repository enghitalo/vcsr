// The NATIVE rendering backend (default; compiled when -d wasm_browser is NOT set).
//
// An in-memory mock DOM (`Node` tree), so the whole engine is testable without a
// browser. It reads a skeleton the way the browser does (parser.parse_html:
// references decoded, whitespace as written, names lowercased) and html()
// serializes a view the way the browser's outerHTML does, so a native test sees
// what Chrome shows. A slot path or anchor the browser couldn't resolve panics
// here too, and so does a node used after its view gave its handle back (in
// the browser that handle is another node by then).
//
// This file is the DOM primitives the bindings are written over (bind.v):
// materialize() and dom_*. The wasm backend (backend_wasm_d_wasm_browser.v)
// provides the same ones over host FFI. Build native tests with -enable-globals.
module runtime

import strings
import vcsr
import vcsr.ast
import vcsr.parser

// NodeRef is how the bindings hold a DOM node: here a `&Node` (the wasm backend
// holds a host handle).
pub type NodeRef = voidptr

// Node is a DOM node — the NATIVE mock backend (an in-memory tree). A node is a
// text node (`is_text`), a comment (`is_comment`) or an element; `text` holds a
// text or comment node's content, decoded as in the DOM. `children` is the
// ORDERED child list — text, comment and element nodes interleaved as in the
// source — so serialization preserves order; `path` indexing counts only element
// children (see element_child), matching the element-child-index paths phase 02
// emits.
@[heap]
struct Node {
mut:
	is_text    bool // text node: `text` is the content; tag/attrs/children unused
	is_comment bool // comment node: a slot anchor (`<!---->`) in a skeleton
	tag        string
	text       string // text/comment content
	attrs      map[string]string
	raw        bool      // a raw-text element (script, style, …): html() writes its text as is
	field      FormField // what a form field holds (see fields_notd_wasm_browser.v)
	children   []&Node   // ordered: text, comment and element nodes
	parent     &Node = unsafe { nil }
	refs       int                // handles a view holds on this node (see hold)
	on         map[string][]fn () // event name → handlers, in order (closure form)
	on_input   fn (v string) = unsafe { nil } // two-way input writer (closure form)
	// what the bindings register (bind.v): listeners by (id, generation)
	listeners map[string][]&ListenerRef // event name → listeners, in order
	writers   []&ListenerRef            // two-way input writers
}

// ListenerRef names a listener in vcsr_listeners, as the host's DOM listener
// does: by id and generation. It has the modifiers the template wrote.
@[heap]
struct ListenerRef {
	id   int
	gen  int
	mods []string
	keys []string
mut:
	done bool // it was `.once`, and has run
}

// set_text sets a node's textContent like the DOM setter: a text or comment
// node takes the string as its content; an element's children are replaced by
// one text node.
fn (mut n Node) set_text(s string) {
	if n.is_text || n.is_comment {
		n.text = s
		return
	}
	n.children = [
		&Node{
			is_text: true
			text:    s
		},
	]
}

// --- the DOM primitives (see bind.v) -----------------------------------------

// dom_mount does nothing: there is no page, and html() shows the view as it is.
fn dom_mount(_root NodeRef, _sel string) {}

// dom_add_style does nothing either: styles() has them.
fn dom_add_style(_css string) {}

// materialize clones the skeleton and resolves every slot's node.
fn materialize(t Template) (NodeRef, []NodeRef) {
	add_style(t.css)
	mut root := build_tree(t)
	mut slots := []NodeRef{cap: t.slots.len}
	for d in t.slots {
		mut n := slot_node(root, d)
		slots << hold(mut n)
	}
	return hold(mut root), slots
}

// hold hands out a handle on `n`: one more a view must give back.
fn hold(mut n Node) NodeRef {
	n.refs++
	vcsr_live_handles++
	return voidptr(n)
}

// node_of is the Node behind a handle. A handle that was given back is no longer
// that node in the browser (the host reuses it), so using one is a bug in the
// runtime: fail loudly.
fn node_of(r NodeRef) &Node {
	n := unsafe { &Node(r) }
	if n.refs <= 0 {
		panic('vcsr: a node was used after its view was disposed')
	}
	return n
}

fn dom_release(r NodeRef) {
	mut n := node_of(r)
	n.refs--
	vcsr_live_handles--
}

fn dom_release_all(rs []NodeRef) {
	for r in rs {
		dom_release(r)
	}
}

fn dom_set_text(r NodeRef, s string) {
	mut n := node_of(r)
	n.set_text(s)
	n.show_select() // an option's text is its value
}

fn dom_set_attr(r NodeRef, name string, v string) {
	mut n := node_of(r)
	n.attrs[name] = v
	if n.tag == 'option' {
		n.show_select()
	} else if name in limits {
		n.show_again()
	}
}

// dom_set_flag is a boolean attribute: there, or not.
fn dom_set_flag(r NodeRef, name string, on bool) {
	mut n := node_of(r)
	n.set_flag(name, on)
}

// dom_set_value gives a form field what a binding makes it hold: `text`, which `name` says
// too if it is not ''. `how` is the bits of bind.v.
fn dom_set_value(r NodeRef, text string, name string, how int) {
	mut n := node_of(r)
	value := GivenValue{
		text:   text
		name:   name
		number: how & how_number != 0
	}
	n.give(value, how)
}

// dom_typed is the text in a field while handlers run for what the user types in it.
fn dom_typed(r NodeRef) ?string {
	n := node_of(r)
	return if n.is_typing() { n.holds() } else { none }
}

fn dom_toggle_class(r NodeRef, name string, on bool) {
	mut n := node_of(r)
	n.toggle_class(name, on)
}

// dom_on is addEventListener: listener (id, gen) runs when `event` fires on the node.
fn dom_on(r NodeRef, event string, mods string, keys string, id int, gen int) {
	mut n := node_of(r)
	mut ls := n.listeners[event] or { []&ListenerRef{} }
	ls << &ListenerRef{
		id:   id
		gen:  gen
		mods: mods.fields()
		keys: if keys == '' { []string{} } else { keys.split('\n') }
	}
	n.listeners[event] = ls
}

// dom_on_input makes (id, gen) a writer of the node's two-way value.
fn dom_on_input(r NodeRef, id int, gen int) {
	mut n := node_of(r)
	n.writers << &ListenerRef{
		id:  id
		gen: gen
	}
}

// dom_insert_before places the node right before `anchor`, in the anchor's
// parent, moving it there if it is in a tree already.
fn dom_insert_before(r NodeRef, anchor NodeRef) {
	mut n := node_of(r)
	at := node_of(anchor)
	if vcsr_moves_blur && n.parent != unsafe { nil } && n.has_focus() {
		blur()
	}
	n.detach()
	mut par := at.parent
	if par == unsafe { nil } {
		panic('vcsr: cannot insert before a node that has no parent')
	}
	par.children.insert(par.index_of(at), n)
	n.parent = par
	par.show_select()
}

// dom_remove takes the node out of its parent (a no-op if it has none). Like
// the browser, it first blurs the focused node if that is going with it, while
// it is still on the page: the handlers of its ancestors run right here.
fn dom_remove(r NodeRef) {
	mut n := node_of(r)
	if n.has_focus() {
		blur()
	}
	par := n.parent
	n.detach()
	if par != unsafe { nil } {
		par.show_select()
	}
}

__global (
	vcsr_focused    &Node = unsafe { nil } // the mock's document.activeElement
	vcsr_moves_blur bool // see moves_blur
)

// moves_blur says whether moving the focused node, or one around it, blurs it: so it
// is in a browser that has no moveBefore. The mock starts as one that has it.
pub fn moves_blur(yes bool) {
	vcsr_moves_blur = yes
}

// focus moves the focus to `n`, as a click or a Tab does.
fn focus(n &Node) {
	if voidptr(vcsr_focused) == voidptr(n) {
		return
	}
	if vcsr_focused != unsafe { nil } {
		blur()
	}
	vcsr_focused = unsafe { n }
	vcsr_selected = false
	for r in n.group() {
		mut button := unsafe { r }
		button.field.last = voidptr(r) == voidptr(n)
	}
	fire(n, name: 'focus')
	fire(n, name: 'focusin')
}

fn blur() {
	mut lost := vcsr_focused
	vcsr_focused = unsafe { nil }
	finish(mut lost)
	lost.field.kept = false
	fire(lost, name: 'blur')
	fire(lost, name: 'focusout')
}

// has_focus reports whether the focused node is `n` or inside it.
fn (n &Node) has_focus() bool {
	return vcsr_focused != unsafe { nil } && n.contains(vcsr_focused)
}

// contains reports whether `other` is `n` or inside it.
fn (n &Node) contains(other &Node) bool {
	mut cur := unsafe { other }
	for cur != unsafe { nil } {
		if voidptr(cur) == voidptr(n) {
			return true
		}
		cur = cur.parent
	}
	return false
}

fn (mut n Node) detach() {
	if n.parent == unsafe { nil } {
		return
	}
	mut par := n.parent
	par.children.delete(par.index_of(n))
	n.parent = unsafe { nil }
}

fn (n &Node) index_of(child &Node) int {
	for i, ch in n.children {
		if voidptr(ch) == voidptr(child) {
			return i
		}
	}
	panic('vcsr: a node is not among the children of its parent')
}

// --- closure bindings (hand-written native code and tests) ----------------------
//
// The generated code uses the closure-free bind_*_ctx of bind.v; these take a
// capturing closure instead, which is handy in a test and does not run on wasm.

// bind_text makes a slot element's textContent follow `get`.
pub fn bind_text(mut ins Instance, i int, get fn () string) {
	mut n := node_of(ins.own.slots[i])
	ins.own.effects << vcsr.view_effect(fn [mut n, get] () {
		n.set_text(get())
	})
}

// bind_attr makes attribute `name` on a slot element follow `get`.
pub fn bind_attr(mut ins Instance, i int, name string, get fn () string) {
	mut n := node_of(ins.own.slots[i])
	ins.own.effects << vcsr.view_effect(fn [mut n, name, get] () {
		n.attrs[name] = get()
	})
}

// bind_event registers a DOM handler (the event name is the slot's `name`).
pub fn bind_event(mut ins Instance, i int, handler fn ()) {
	name := ins.descs[i].name
	mut n := node_of(ins.own.slots[i])
	mut hs := n.on[name] or { []fn (){} }
	hs << handler
	n.on[name] = hs
}

// bind_value is two-way: the slot's value follows `get`, and an input event
// writes the new value back through `set`.
pub fn bind_value(mut ins Instance, i int, get fn () string, set fn (v string)) {
	mut n := node_of(ins.own.slots[i])
	ins.own.effects << vcsr.view_effect(fn [mut n, get] () {
		n.give(GivenValue{ text: get() }, how_bound)
	})
	n.on_input = set
}

// toggle_class is classList.toggle(name, on) on the mock: the class attribute
// is created when a class is added, and kept (maybe empty) once it exists.
// Like classList, a change rewrites the attribute as the de-duplicated list.
fn (mut n Node) toggle_class(name string, on bool) {
	if 'class' !in n.attrs && !on {
		return
	}
	mut list := []string{}
	for c in (n.attrs['class'] or { '' }).fields() {
		if c !in list && (on || c != name) {
			list << c
		}
	}
	if on && name !in list {
		list << name
	}
	n.attrs['class'] = list.join(' ')
}

// styles returns the scoped stylesheets the views built so far added to the
// page, in order (each component's once) — what the wasm host puts in <head>.
pub fn styles() []string {
	return vcsr_styles.clone()
}

// --- host-event entry points (what a test drives) ------------------------------

// events that do not bubble: only the listeners of the node they fire on run
const no_bubble = ['focus', 'blur', 'mouseenter', 'mouseleave', 'pointerenter', 'pointerleave',
	'load', 'error', 'scroll', 'toggle', 'invalid']

// RunningEvent is what the handlers that are running are for.
struct RunningEvent {
	event  vcsr.DomEvent
	target &Node = unsafe { nil } // the node it fired on
	// even if other events fire meanwhile:
	typing  &Node = unsafe { nil } // the field the user is typing in
	clicked &Node = unsafe { nil } // what they clicked
}

__global (
	vcsr_now RunningEvent
)

// begin makes event `e`, fired on `target`, the one whose handlers are running. It returns
// the one before, to put back when they are done.
fn begin(target &Node, e vcsr.DomEvent) RunningEvent {
	outer := vcsr_now
	vcsr_now = RunningEvent{
		event:   e
		target:  unsafe { target }
		typing:  if e.name == 'input' { unsafe { target } } else { outer.typing }
		clicked: if e.name == 'click' { unsafe { target } } else { outer.clicked }
	}
	return outer
}

// event is the event whose handler is running: `$event` in a template. Its value is that of
// the field or the button it fired on, or in.
pub fn event() vcsr.DomEvent {
	target := vcsr_now.target
	if target == unsafe { nil } {
		return vcsr.DomEvent{}
	}
	field := target.closest(with_value)
	return vcsr.DomEvent{
		...vcsr_now.event
		value:   if field == unsafe { nil } { '' } else { field.holds() }
		checked: target.tag == 'input' && target.is_on()
	}
}

// fire dispatches event `e` on `target` the way the DOM does: the listeners of
// the target run, then (for an event that bubbles) those of each ancestor, as
// they were when the event fired. A listener a previous one freed (its view
// was disposed) does not run. Like dispatchEvent, it returns false if one of them
// prevented what the browser does by itself.
fn fire(target &Node, e vcsr.DomEvent) bool {
	return run_path(event_path(target, e.name), e)
}

// event_path is the nodes `event` visits when it fires on `target`: the target,
// then its ancestors at that moment if the event bubbles.
fn event_path(target &Node, event string) []&Node {
	mut path := [target]
	if event !in no_bubble {
		for path.last().parent != unsafe { nil } {
			path << path.last().parent
		}
	}
	return path
}

fn run_path(path []&Node, e vcsr.DomEvent) bool {
	if path.len == 0 {
		return true
	}
	outer := begin(path[0], e)
	mut allowed := true
	for i, n in path {
		for h in n.on[e.name] or { []fn (){} } {
			h() // closure handler
		}
		mut stopped := false
		for mut l in n.listeners[e.name] or { []&ListenerRef{} } {
			if !l.wants(e, voidptr(n) == voidptr(path[0])) {
				continue
			}
			l.done = 'once' in l.mods
			allowed = allowed && 'prevent' !in l.mods
			stopped = stopped || 'stop' in l.mods
			run_listener(l.id, l.gen)
		}
		if i == 0 && e.name == 'change' {
			mut field := unsafe { n }
			field.correct()
		}
		if stopped {
			break
		}
	}
	vcsr_now = outer
	return allowed
}

// wants reports whether the listener's modifiers let `e` through. `own` is whether it
// fired on the listener's own node.
fn (l &ListenerRef) wants(e vcsr.DomEvent, own bool) bool {
	return !l.done && (own || 'self' !in l.mods) && (e.ctrl || 'ctrl' !in l.mods)
		&& (e.shift || 'shift' !in l.mods) && (e.alt || 'alt' !in l.mods)
		&& (e.meta || 'meta' !in l.mods)
		&& (l.keys.len == 0 || (if e.key.len == 1 { e.key.to_lower() } else { e.key }) in l.keys)
}

// dispatch fires `event` on slot `i` — what the host's event bridge does when
// a real DOM event arrives.
pub fn (mut ins Instance) dispatch(i int, event string) {
	fire(node_of(ins.own.slots[i]), name: event)
}

// input simulates a user typing into slot `i`.
pub fn (mut ins Instance) input(i int, v string) {
	mut n := node_of(ins.own.slots[i])
	n.type_text(v)
}

// value_of reads a slot element's current value — what the host reads off the
// DOM node (form value isn't serialized into html()).
pub fn (ins Instance) value_of(i int) string {
	return node_of(ins.own.slots[i]).holds()
}

// --- the native mock DOM ----------------------------------------------------

// build_tree parses the static skeleton into a node tree the way the browser
// does (parser.parse_html), so the element-child indexing matches the emitted
// paths and the text matches the page. A skeleton whose root is SVG or MathML
// is parsed inside `<svg>` / `<math>` (t.wrap), as the host does. vcsr emitted
// the skeleton, so one that does not parse is a bug in vcsr: fail loudly.
fn build_tree(t Template) &Node {
	html := if t.wrap == '' { t.html } else { '<${t.wrap}>${t.html}</${t.wrap}>' }
	tree := parser.parse_html(html) or {
		panic('vcsr: the native mock cannot parse a compiled skeleton (${err.msg()}): ${html}')
	}
	mut root := convert(tree.root)
	if t.wrap != '' {
		root = element_child(root, 0)
		root.parent = unsafe { nil }
	}
	return root
}

// convert turns an AST element into a mock Node, preserving child ORDER: static
// attrs carried over; text and comment children become text and comment nodes
// in place; element children are recursed. Text nodes stay in `children` so
// they keep their position relative to elements.
fn convert(n ast.Node) &Node {
	mut node := &Node{
		tag: n.tag
		raw: n.raw_text
	}
	for a in n.attrs {
		node.attrs[a.name] = a.value
	}
	for ch in n.children {
		match ch.kind {
			.text {
				node.children << &Node{
					is_text: true
					text:    ch.text
					parent:  node
				}
			}
			.element, .component {
				mut child := convert(ch)
				child.parent = node
				node.children << child
			}
			.comment {
				node.children << &Node{
					is_comment: true
					text:       ch.text
					parent:     node
				}
			}
			.interpolation {} // HTML has none
		}
	}
	return node
}

// slot_node resolves a slot's node: the element at `path`, or — for an
// anchored slot — that element's anchor-th comment child. An anchored TEXT slot
// gets a fresh text node inserted before its anchor, which its binding patches.
fn slot_node(root &Node, d SlotDesc) &Node {
	mut n := node_at(root, d.path)
	if d.anchor < 0 {
		return n
	}
	mut k := 0
	for i, ch in n.children {
		if !ch.is_comment {
			continue
		}
		if k == d.anchor {
			if d.kind != .text {
				return ch
			}
			t := &Node{
				is_text: true
				parent:  n
			}
			n.children.insert(i, t)
			return t
		}
		k++
	}
	panic('vcsr: anchor ${d.anchor} not found in <${n.tag}>') // what the host throws
}

// node_at walks `path` down element children (text nodes don't count, matching
// the element-child-index path scheme) from the clone root.
fn node_at(root &Node, path []int) &Node {
	mut cur := unsafe { root } // only the pointer moves; nothing is written through it
	for idx in path {
		cur = element_child(cur, idx)
	}
	return cur
}

// element_child returns the `idx`-th ELEMENT child of `n`, skipping text and
// comment nodes. A path that doesn't resolve means vcsr's tree and the
// browser's differ, which the host can't patch either: fail loudly.
fn element_child(n &Node, idx int) &Node {
	mut ei := 0
	for ch in n.children {
		if ch.is_text || ch.is_comment {
			continue
		}
		if ei == idx {
			return ch
		}
		ei++
	}
	panic('vcsr: no element child ${idx} in <${n.tag}>')
}

// html serializes the live tree the way the browser's outerHTML does: text and
// attribute values escaped, comments and void elements as HTML writes them.
pub fn (v View) html() string {
	mut sb := strings.new_builder(128)
	// read past the handle: a disposed view still shows what it last was
	write_html(mut sb, unsafe { &Node(v.root) }, false)
	return sb.str()
}

fn write_html(mut sb strings.Builder, n &Node, raw bool) {
	if n.is_text {
		if raw {
			sb.write_string(n.text)
		} else {
			write_escaped(mut sb, n.text, false)
		}
		return
	}
	if n.is_comment {
		sb.write_string('<!--')
		sb.write_string(n.text)
		sb.write_string('-->')
		return
	}
	sb.write_u8(`<`)
	sb.write_string(n.tag)
	for k, val in n.attrs {
		sb.write_u8(` `)
		sb.write_string(k)
		sb.write_string('="')
		write_escaped(mut sb, val, true)
		sb.write_u8(`"`)
	}
	sb.write_u8(`>`)
	if parser.is_void(n.tag) {
		return
	}
	for ch in n.children {
		write_html(mut sb, ch, n.raw)
	}
	sb.write_string('</')
	sb.write_string(n.tag)
	sb.write_u8(`>`)
}

// write_escaped escapes text the way the HTML serializer does: `&`, a no-break
// space, `<` and `>`, plus `"` in an attribute value.
fn write_escaped(mut sb strings.Builder, s string, in_attr bool) {
	mut i := 0
	for i < s.len {
		c := s[i]
		if c == `&` {
			sb.write_string('&amp;')
		} else if c == `<` {
			sb.write_string('&lt;')
		} else if c == `>` {
			sb.write_string('&gt;')
		} else if c == `"` && in_attr {
			sb.write_string('&quot;')
		} else if c == 0xC2 && i + 1 < s.len && s[i + 1] == 0xA0 {
			sb.write_string('&nbsp;') // U+00A0 in UTF-8
			i++
		} else {
			sb.write_u8(c)
		}
		i++
	}
}
