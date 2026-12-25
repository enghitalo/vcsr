module main

import vcsr { EmitterOf, Prop }

// Life tells when it gets on the page and when it leaves it.
@[vcsr.Component]
struct Life {
	name Prop[string]
	tell EmitterOf[string]
}

fn (mut l Life) on_mount() {
	l.tell.emit('+' + l.name.get())
}

fn (mut l Life) on_destroy() {
	l.tell.emit('-' + l.name.get())
}
