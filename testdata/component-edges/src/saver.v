module main

import vcsr { EmitterOf, Prop, Signal, signal }

// Saver has an effect of its own, which goes away with it.
@[vcsr.Component]
struct Saver {
	name  Prop[string]
	saved EmitterOf[string]
mut:
	left &Signal[bool] = signal(false)
}

fn (mut s Saver) on_mount() {
	vcsr.effect_ctx(save, voidptr(s))
}

fn (mut s Saver) on_destroy() {
	s.left.set(true) // nothing follows it any more
}

fn save(p voidptr) {
	s := unsafe { &Saver(p) }
	s.saved.emit(s.name.get() + if s.left.get() { '?' } else { '' })
}
