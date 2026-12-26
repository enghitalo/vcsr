// What a component is given by the one that uses it, and what it tells it back.
//
//	import vcsr { EmitterOf, Prop, prop }
//
//	@[vcsr.Component]
//	struct Stars {
//		label string                  // <Stars label="Quality" />: set once
//		value Prop[int] = prop(3)     // <Stars :value="track.stars" />: follows it
//		rated EmitterOf[int]          // <Stars @rated="rate($event)" />
//	}
//
// Like signals, they are closure-free (a top-level fn and its context), so they run on
// wasm.
module vcsr

// Prop is a value the component is given. It follows the expression of whoever gives
// it: get() evaluates that, so what reads the prop runs again when a signal in there is
// written. A component cannot write its props; a field that both write is a &Signal.
pub struct Prop[T] {
	val  T
	ctx  voidptr
	read fn (ctx voidptr) T = unsafe { nil }
mut:
	life &ComponentLife = unsafe { nil }
}

// ComponentLife is what the props of a component share with its view, which says when it
// leaves the page.
@[heap]
pub struct ComponentLife {
mut:
	left u32 // the change that takes it away (see vcsr_change)
}

// leave says that the component leaves, in the change that is going on.
pub fn (mut l ComponentLife) leave() {
	l.left = vcsr_change
}

// prop is a Prop that stays `v`: the default of a field.
pub fn prop[T](v T) Prop[T] {
	return Prop[T]{
		val: v
	}
}

// prop_ctx is a Prop that is `read(ctx)`.
pub fn prop_ctx[T](ctx voidptr, read fn (ctx voidptr) T) Prop[T] {
	return Prop[T]{
		ctx:  ctx
		read: read
	}
}

// get is the value now; the running effect runs again when it changes.
//
// While its component leaves the page it is the value from before the change that takes it
// away: what the expression is about may be gone (`:name="items[0]"`, now that the list is
// empty), and an on_destroy(), its own or that of a component in it, still asks for it.
pub fn (p Prop[T]) get() T {
	if p.read == unsafe { nil } {
		return p.val
	}
	if p.life == unsafe { nil } || p.life.left != vcsr_change || !changing() {
		return p.read(p.ctx)
	}
	vcsr_before++
	v := p.read(p.ctx)
	vcsr_before--
	return v
}

// lives says whose prop it is.
pub fn (mut p Prop[T]) lives(life &ComponentLife) {
	p.life = unsafe { life }
}

// peek is the value now, without making the running effect depend on it.
pub fn (p Prop[T]) peek() T {
	untrack_begin()
	v := p.get()
	untrack_end()
	return v
}

// Emitter is an event of a component: emit() runs the handler that whoever uses the
// component gave it (`@closed="hide"`), if any.
pub struct Emitter {
	ctx voidptr
	run fn (ctx voidptr) = unsafe { nil }
}

// emitter_ctx is the Emitter that runs `run(ctx)`.
pub fn emitter_ctx(ctx voidptr, run fn (ctx voidptr)) Emitter {
	return Emitter{
		ctx: ctx
		run: run
	}
}

pub fn (e Emitter) emit() {
	if e.run != unsafe { nil } {
		untrack_begin()
		e.run(e.ctx)
		untrack_end()
	}
}

// EmitterOf is an event that brings a value, which is `$event` in the handler.
pub struct EmitterOf[T] {
	ctx voidptr
	run fn (ctx voidptr, value T) = unsafe { nil }
}

// emitter_of_ctx is the EmitterOf that runs `run(ctx, value)`.
pub fn emitter_of_ctx[T](ctx voidptr, run fn (ctx voidptr, value T)) EmitterOf[T] {
	return EmitterOf[T]{
		ctx: ctx
		run: run
	}
}

pub fn (e EmitterOf[T]) emit(value T) {
	if e.run != unsafe { nil } {
		untrack_begin()
		e.run(e.ctx, value)
		untrack_end()
	}
}
