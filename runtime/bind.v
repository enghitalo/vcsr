// The bindings: what a generated view() calls to wire the slots of a cloned
// template to the reactive layer.
//
// They are written once, here, over the few DOM primitives each backend
// provides (materialize and dom_*, see backend_*.v), so the native mock DOM and
// the browser run the same binding code. Everything is closure-free (a
// top-level fn plus a `voidptr` context), so it runs on wasm; see ../signal.v.
//
// A View OWNS what its bindings created: effects, DOM listeners, the node
// handles of its slots, and the rows of its @if / @for blocks. dispose() gives
// all of it back, so a row that goes away leaves nothing behind.
module runtime

import vcsr

// Instance is one clone of a template while view() binds its slots.
pub struct Instance {
mut:
	root  NodeRef
	descs []SlotDesc
	own   &Owned = unsafe { nil }
}

// View is a live clone: its root node, and what to give back when it goes
// away. Copies of a View share that, so disposing any of them disposes it once.
pub struct View {
pub:
	root NodeRef
mut:
	own &Owned = unsafe { nil }
}

// Owned is what a view's bindings created.
@[heap]
struct Owned {
mut:
	slots     []NodeRef // the node of each slot, by slot index
	effects   []&vcsr.Effect
	listeners []int // ids in vcsr_listeners
	blocks    []Block
	gone      bool
}

// Block is a part of a view whose rows come and go (@if, @for). The view that
// holds it drops the rows it is showing when the view itself goes away.
struct Block {
	drop fn (p voidptr) = unsafe { nil }
	p    voidptr
}

// instance clones the skeleton and resolves every slot's node. The receiver is
// by value because codegen calls it on a `const` Template.
pub fn (t Template) instance() Instance {
	root, slots := materialize(t)
	return Instance{
		root:  root
		descs: t.slots
		own:   &Owned{
			slots: slots
		}
	}
}

// view hands back the live root, with everything the bindings created.
pub fn (mut ins Instance) view() View {
	return View{
		root: ins.root
		own:  ins.own
	}
}

// dispose tears the view down: its effects stop, the rows of its blocks and its
// DOM listeners go, its root leaves the page, and every node handle is given
// back. A view that was disposed already, or never built, is left alone.
pub fn (mut v View) dispose() {
	if v.own != unsafe { nil } {
		v.own.drop(v.root, true)
	}
}

// dispose is View.dispose for an instance whose view() was not taken.
pub fn (mut ins Instance) dispose() {
	ins.own.drop(ins.root, true)
}

// drop is dispose. `detach` is false for a row inside a row that is being
// dropped: its root leaves the page with the outer one.
fn (mut o Owned) drop(root NodeRef, detach bool) {
	if o.gone {
		return
	}
	o.gone = true
	for mut e in o.effects {
		e.dispose()
	}
	for b in o.blocks {
		b.drop(b.p)
	}
	// the listeners go before the root leaves the page: removing a focused
	// node fires `blur` on it, which must not reach a view that is going away
	for id in o.listeners {
		free_listener(id)
	}
	if detach {
		dom_remove(root)
	}
	dom_release_all(o.slots)
	dom_release(root)
	o.effects = []
	o.blocks = []
	o.listeners = []
	o.slots = []
}

// --- DOM listeners -------------------------------------------------------------

// Listener is a handler the host calls back by (id, generation): an event
// handler (`run`) or the writer of a two-way binding (`set`), with its context.
// The generation is bumped when the listener is freed, so a DOM listener that
// outlives its view (the browser still runs the listeners of a node an earlier
// listener removed) finds nothing to run, even once the id is used again.
struct Listener {
mut:
	run fn (ctx voidptr)           = unsafe { nil }
	set fn (ctx voidptr, v string) = unsafe { nil }
	ctx voidptr
	gen int
}

__global (
	vcsr_listeners      []Listener
	vcsr_free_listeners []int // freed ids, reused first
)

// new_listener stores `l` and returns its id and generation.
fn new_listener(l Listener) (int, int) {
	if vcsr_free_listeners.len == 0 {
		vcsr_listeners << l
		return vcsr_listeners.len - 1, 0
	}
	id := vcsr_free_listeners.pop()
	gen := vcsr_listeners[id].gen
	vcsr_listeners[id] = Listener{
		...l
		gen: gen
	}
	return id, gen
}

fn free_listener(id int) {
	vcsr_listeners[id] = Listener{
		gen: vcsr_listeners[id].gen + 1
	}
	vcsr_free_listeners << id
}

// live_listener returns listener `id` if it is still the one registered as
// generation `gen`.
fn live_listener(id int, gen int) ?Listener {
	if id < 0 || id >= vcsr_listeners.len || vcsr_listeners[id].gen != gen {
		return none
	}
	return vcsr_listeners[id]
}

// run_listener is what a DOM event does: run handler (id, gen), if it is live.
// The event can fire inside an effect (a row that leaves the page blurs its
// focused node): what the handler reads is no dependency of that effect.
fn run_listener(id int, gen int) {
	if l := live_listener(id, gen) {
		if l.run != unsafe { nil } {
			vcsr.untrack_begin()
			l.run(l.ctx)
			vcsr.untrack_end()
		}
	}
}

// run_input_listener is what an `input` event does on a two-way-bound node:
// hand the node's new value to writer (id, gen), if it is live.
fn run_input_listener(id int, gen int, v string) {
	if l := live_listener(id, gen) {
		if l.set != unsafe { nil } {
			l.set(l.ctx, v)
		}
	}
}

// live_listeners is how many DOM listeners the views alive now hold (a view
// that leaks its listeners shows up here).
pub fn live_listeners() int {
	return vcsr_listeners.len - vcsr_free_listeners.len
}

// --- the bindings ----------------------------------------------------------------

@[heap]
struct TextBind {
	node NodeRef
	ctx  voidptr
	get  fn (ctx voidptr) string = unsafe { nil }
mut:
	last    string // what the node shows, once `written`
	written bool
}

// patch_text writes the text only when it changed: an effect also re-runs when
// a signal is set to the value it had, and a DOM write is the costly part.
fn patch_text(p voidptr) {
	mut b := unsafe { &TextBind(p) }
	s := b.get(b.ctx)
	if b.written && s == b.last {
		return
	}
	b.last = s
	b.written = true
	dom_set_text(b.node, s)
}

// bind_text_ctx makes slot `i`'s textContent follow `get(ctx)`.
pub fn bind_text_ctx(mut ins Instance, i int, ctx voidptr, get fn (ctx voidptr) string) {
	b := &TextBind{
		node: ins.own.slots[i]
		ctx:  ctx
		get:  get
	}
	ins.own.effects << vcsr.view_effect_ctx(patch_text, voidptr(b))
}

@[heap]
struct AttrBind {
	node NodeRef
	name string
	ctx  voidptr
	get  fn (ctx voidptr) string = unsafe { nil }
mut:
	last    string
	written bool
}

fn patch_attr(p voidptr) {
	mut b := unsafe { &AttrBind(p) }
	v := b.get(b.ctx)
	if b.written && v == b.last {
		return
	}
	b.last = v
	b.written = true
	dom_set_attr(b.node, b.name, v)
}

// bind_attr_ctx makes attribute `name` on slot `i` follow `get(ctx)`.
pub fn bind_attr_ctx(mut ins Instance, i int, name string, ctx voidptr, get fn (ctx voidptr) string) {
	b := &AttrBind{
		node: ins.own.slots[i]
		name: name
		ctx:  ctx
		get:  get
	}
	ins.own.effects << vcsr.view_effect_ctx(patch_attr, voidptr(b))
}

// bind_event_ctx runs `handler(ctx)` when the slot's event (its `name`) fires on
// slot `i`.
pub fn bind_event_ctx(mut ins Instance, i int, ctx voidptr, handler fn (ctx voidptr)) {
	id, gen := new_listener(Listener{
		run: handler
		ctx: ctx
	})
	ins.own.listeners << id
	dom_on(ins.own.slots[i], ins.descs[i].name, id, gen)
}

@[heap]
struct ValueBind {
	node NodeRef
	ctx  voidptr
	get  fn (ctx voidptr) string = unsafe { nil }
}

// patch_value always writes: the user changes the node's value too, so what it
// showed last is not what it shows now.
fn patch_value(p voidptr) {
	b := unsafe { &ValueBind(p) }
	dom_set_value(b.node, b.get(b.ctx))
}

// bind_value_ctx is two-way: slot `i`'s value follows `get(ctx)`, and an
// `input` event on it runs `set(ctx, v)` with the new value.
pub fn bind_value_ctx(mut ins Instance, i int, ctx voidptr, get fn (ctx voidptr) string, set fn (ctx voidptr, v string)) {
	node := ins.own.slots[i]
	b := &ValueBind{
		node: node
		ctx:  ctx
		get:  get
	}
	ins.own.effects << vcsr.view_effect_ctx(patch_value, voidptr(b))
	id, gen := new_listener(Listener{
		set: set
		ctx: ctx
	})
	ins.own.listeners << id
	dom_on_input(node, id, gen)
}

@[heap]
struct ToggleBind {
	node NodeRef
	name string
	ctx  voidptr
	get  fn (ctx voidptr) bool = unsafe { nil }
mut:
	state int = -1 // 1 on, 0 off, -1 not written yet
}

fn patch_toggle(p voidptr) {
	mut b := unsafe { &ToggleBind(p) }
	state := if b.get(b.ctx) { 1 } else { 0 }
	if state == b.state {
		return
	}
	b.state = state
	dom_toggle_class(b.node, b.name, state == 1)
}

// bind_toggle_ctx keeps class `name` (the slot's name) on slot `i` while
// `get(ctx)` is true: class:name="expr".
pub fn bind_toggle_ctx(mut ins Instance, i int, ctx voidptr, get fn (ctx voidptr) bool) {
	b := &ToggleBind{
		node: ins.own.slots[i]
		name: ins.descs[i].name
		ctx:  ctx
		get:  get
	}
	ins.own.effects << vcsr.view_effect_ctx(patch_toggle, voidptr(b))
}

@[heap]
struct ClassesBind {
	node  NodeRef
	ctx   voidptr
	get   fn (ctx voidptr) string = unsafe { nil }
	owned string // classes :class must not remove (the slot's name)
mut:
	last string // the classes added last time
}

fn patch_classes(p voidptr) {
	mut b := unsafe { &ClassesBind(p) }
	now := b.get(b.ctx)
	gone, added := class_diff(b.last, now, b.owned)
	for c in gone {
		dom_toggle_class(b.node, c, false)
	}
	for c in added {
		dom_toggle_class(b.node, c, true)
	}
	b.last = now
}

// bind_classes_ctx adds the classes `get(ctx)` names to slot `i`, beside its
// static ones: :class="expr".
pub fn bind_classes_ctx(mut ins Instance, i int, ctx voidptr, get fn (ctx voidptr) string) {
	b := &ClassesBind{
		node:  ins.own.slots[i]
		owned: ins.descs[i].name
		ctx:   ctx
		get:   get
	}
	ins.own.effects << vcsr.view_effect_ctx(patch_classes, voidptr(b))
}

// --- blocks: rows that come and go -----------------------------------------------

@[heap]
struct IfBind {
	anchor NodeRef
	ctx    voidptr
	pick   fn (ctx voidptr) int              = unsafe { nil }
	build  fn (ctx voidptr, branch int) View = unsafe { nil }
mut:
	shown int = -1 // the branch on the page; -1: none
	row   View // its view, while one is shown
	gone  bool // the view that holds this block was disposed
}

// patch_if puts the branch `pick` chooses on the page, right before the anchor,
// in place of the one that was there.
fn patch_if(p voidptr) {
	mut b := unsafe { &IfBind(p) }
	mut branch := b.pick(b.ctx)
	if branch == b.shown {
		return
	}
	if b.shown >= 0 {
		b.shown = -1
		b.row.dispose()
		// taking a row off the page can run a handler somewhere else (a focused
		// node that is removed fires `blur` and `focusout`). If that disposed
		// the view this block is in, the anchor is gone too; if it triggered
		// effects older than this one (a condition above, say), they go first;
		// if it changed what the conditions read, the branch picked before it may
		// not hold any more.
		if b.gone || vcsr.yield_to_older() {
			return
		}
		branch = b.pick(b.ctx)
	}
	if branch < 0 {
		return
	}
	// the row's bindings are effects of their own; nothing else that building
	// the row reads is a reason to pick a branch again
	vcsr.untrack_begin()
	row := b.build(b.ctx, branch)
	vcsr.untrack_end()
	dom_insert_before(row.root, b.anchor)
	b.row = row
	b.shown = branch
}

// drop_if is what the view that holds the block does when it goes away. The
// row leaves the page with that view, so it is not taken off it here.
fn drop_if(p voidptr) {
	mut b := unsafe { &IfBind(p) }
	b.gone = true
	if b.shown >= 0 {
		b.shown = -1
		b.row.own.drop(b.row.root, false)
	}
}

// bind_if_ctx renders an @if / @else-if / @else chain at anchor `i`.
// `pick(ctx)` says which branch holds (its index in the chain, or -1 for
// none), and `build(ctx, branch)` makes that branch's view. Only the branch
// that holds exists: the one it replaces is disposed.
pub fn bind_if_ctx(mut ins Instance, i int, ctx voidptr, pick fn (ctx voidptr) int, build fn (ctx voidptr, branch int) View) {
	b := &IfBind{
		anchor: ins.own.slots[i]
		ctx:    ctx
		pick:   pick
		build:  build
	}
	ins.own.blocks << Block{
		drop: drop_if
		p:    voidptr(b)
	}
	ins.own.effects << vcsr.view_effect_ctx(patch_if, voidptr(b))
}

@[heap]
struct ListBind {
	node  NodeRef
	ctx   voidptr
	count fn (ctx voidptr) int = unsafe { nil }
}

// patch_list writes the live item count onto the @for anchor comment (the rows
// render at roadmap 5; see list_anchor_text).
fn patch_list(p voidptr) {
	b := unsafe { &ListBind(p) }
	dom_set_text(b.node, list_anchor_text(b.count(b.ctx)))
}

// bind_list_ctx keeps @for anchor `i`'s item count `count(ctx)` live.
pub fn bind_list_ctx(mut ins Instance, i int, ctx voidptr, count fn (ctx voidptr) int) {
	b := &ListBind{
		node:  ins.own.slots[i]
		ctx:   ctx
		count: count
	}
	ins.own.effects << vcsr.view_effect_ctx(patch_list, voidptr(b))
}
