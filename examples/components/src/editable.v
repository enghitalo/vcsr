// Editable — a text that the user can change where it is. What is typed is its own until
// the user is done: Enter, or leaving the field, tells it; Esc takes it back.
module main

import vcsr { EmitterOf, Prop, Signal, signal }

@[vcsr.Component]
struct Editable {
	label string
	text  Prop[string]
	saved EmitterOf[string]
mut:
	draft &Signal[string] = signal('')
}

// on_mount runs when the field is on the page: the draft starts as the text it is given.
fn (mut e Editable) on_mount() {
	e.draft.set(e.text.peek())
}

fn (mut e Editable) save() {
	text := e.draft.peek().trim_space()
	if text == '' {
		e.draft.set(e.text.peek())
	} else if text != e.text.peek() {
		e.saved.emit(text)
	}
}
