// Child components, and what a component runs when it gets on the page or leaves it.
//
// A child is a view of its own, which the view that uses it holds as a block: it goes
// before its anchor, and away with the view around it. Its props are read through that
// one (see vcsr.Prop), so nothing here follows them.
module runtime

import vcsr

@[heap]
struct ChildBind {
mut:
	view View
}

// bind_child_ctx puts a child component at anchor `i`: `build(ctx)` makes it.
pub fn bind_child_ctx(mut ins Instance, i int, ctx voidptr, build fn (ctx voidptr) View) {
	b := &ChildBind{
		view: build(ctx)
	}
	dom_insert_before(b.view.root, ins.own.slots[i])
	ins.own.blocks << Block{
		enter: enter_child
		drop:  drop_child
		p:     voidptr(b)
	}
}

fn enter_child(p voidptr) {
	mut b := unsafe { &ChildBind(p) }
	b.view.own.enter()
}

fn drop_child(p voidptr) {
	mut b := unsafe { &ChildBind(p) }
	b.view.own.drop(b.view.root, false)
}

// instance is what a component whose template is another component binds to: it has the
// view of that one.
pub fn (v View) instance() Instance {
	return Instance{
		root: v.root
		own:  unsafe { v.own }
	}
}

// Hooks is what a component runs when its view is on the page, and when it is about to
// leave it.
@[params]
pub struct Hooks {
pub:
	on_mount   fn (ctx voidptr) = unsafe { nil }
	on_destroy fn (ctx voidptr) = unsafe { nil }
	// makes the props stay as they are, before any on_destroy() (see vcsr.Prop.remember)
	stay fn (ctx voidptr) = unsafe { nil }
}

// Hooked is the hooks of a component, and the component. A view has those of each one it
// is the view of (see View.instance), the inner one first.
struct Hooked {
	Hooks
	ctx voidptr
mut:
	mounted bool // on_mount() ran; on_destroy() is for those only
}

// bind_hooks_ctx makes the view run a component's on_mount() and on_destroy().
pub fn bind_hooks_ctx(mut ins Instance, ctx voidptr, hooks Hooks) {
	ins.own.hooks << Hooked{
		Hooks: hooks
		ctx:   ctx
	}
}

// enter is the view getting on the page, with the views in it: their on_mount() goes
// first. It waits until the page shows everything that changed with it.
fn (mut o Owned) enter() {
	if o.live {
		return
	}
	o.live = true
	for b in o.blocks {
		b.enter(b.p)
	}
	if o.hooks.len > 0 {
		vcsr.after_flush(run_on_mount, voidptr(o))
	}
}

fn run_on_mount(p voidptr) {
	mut o := unsafe { &Owned(p) }
	for i := 0; i < o.hooks.len && !o.gone; i++ { // it may have left in the meantime
		o.hooks[i].mounted = true
		h := o.hooks[i]
		if h.on_mount != unsafe { nil } {
			vcsr.effects_into(mut o.effects, h.on_mount, h.ctx) // they go away with the view
		}
	}
	if o.gone { // since then, or in there
		o.stop_effects()
	}
}

// leave runs on_destroy(), before that of the views in it. The nodes are still there, but
// the view does not follow its signals any more.
fn (mut o Owned) leave() {
	vcsr.untrack_begin()
	for i := o.hooks.len - 1; i >= 0; i-- {
		h := o.hooks[i]
		if h.stay != unsafe { nil } {
			h.stay(h.ctx)
		}
		if h.mounted && h.on_destroy != unsafe { nil } {
			h.on_destroy(h.ctx)
		}
	}
	vcsr.untrack_end()
}
