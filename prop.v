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
	last voidptr // the &PropLast[T] of one that remembers: see remember
}

// PropLast is the value that a Prop had when it was last read.
@[heap]
struct PropLast[T] {
mut:
	val   T
	known bool // it was read
	stays bool // its component leaves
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
pub fn (p Prop[T]) get() T {
	if p.read == unsafe { nil } {
		return p.val
	}
	if p.last == unsafe { nil } {
		return p.read(p.ctx)
	}
	mut last := unsafe { &PropLast[T](p.last) }
	if !last.stays || !last.known {
		last.val = p.read(p.ctx)
		last.known = true
	}
	return last.val
}

// remember makes a Prop note what is read. By the time its component leaves, what the
// expression is about may be gone (`:name="items[0]"`, once the list is empty), and an
// on_destroy(), its own or that of a component in it, still asks for the value: see stay.
pub fn (mut p Prop[T]) remember() {
	if p.read != unsafe { nil } {
		p.last = voidptr(&PropLast[T]{})
	}
}

// stay makes a Prop that remembers keep the value it had last: its component is leaving.
pub fn (p Prop[T]) stay() {
	if p.last != unsafe { nil } {
		mut last := unsafe { &PropLast[T](p.last) }
		last.stays = true
	}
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
