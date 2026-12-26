module main

import vcsr { EmitterOf, Prop }

// Wrap is another component with something decided: the page shows that one, and both run
// their hooks.
@[vcsr.Component]
struct Wrap {
	name Prop[string]
	tell EmitterOf[string]
}

fn (mut w Wrap) on_mount() {
	w.tell.emit('+' + w.name.get())
}

fn (mut w Wrap) on_destroy() {
	w.tell.emit('-' + w.name.get())
}
