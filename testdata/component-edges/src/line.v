module main

import vcsr { Emitter, EmitterOf, Prop, Signal, signal }
import store

// Line is a row of a list: what it is given has a type of another module, it has state of
// its own, and it tells what happened to it.
@[vcsr.Component]
struct Line {
	track   Prop[store.Track]
	index   Prop[int]
	gone    Emitter
	renamed EmitterOf[string]
	picked  EmitterOf[store.Track]
mut:
	open &Signal[bool] = signal(false)
}

fn (mut l Line) toggle() {
	l.open.set(!l.open.get())
}
