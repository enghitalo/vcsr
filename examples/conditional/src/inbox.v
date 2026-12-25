// Inbox — LOGIC only; the template is inbox.html and its styles inbox.css.
module main

import vcsr { Signal, signal }

@[vcsr.Component]
struct Inbox {
mut:
	unread  &Signal[int]    = signal(0)
	open    &Signal[bool]   = signal(false)
	subject &Signal[string] = signal('')
	sent    &Signal[int]    = signal(0)
}

fn (mut i Inbox) receive() {
	i.unread.set(i.unread.get() + 1)
}

fn (mut i Inbox) read_all() {
	i.unread.set(0)
}

fn (mut i Inbox) toggle() {
	i.open.set(!i.open.get())
}

// send runs from a button inside the draft, and closes the draft it is in
fn (mut i Inbox) send() {
	i.sent.set(i.sent.get() + 1)
	i.subject.set('')
	i.open.set(false)
}
