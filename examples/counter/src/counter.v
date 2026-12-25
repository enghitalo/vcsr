// What the counter knows and does. What it shows is in counter.html, and how it looks in
// counter.css.
module main

import vcsr { Signal, signal }

// @[vcsr.Component] marks the struct that vcsr makes a view for (in counter.gen.v).
@[vcsr.Component]
struct Counter {
mut:
	count &Signal[int] = signal(0)
}

fn (mut c Counter) inc() {
	c.count.update(fn (n int) int {
		return n + 1
	})
}

// A method with no arguments is a value of the template: `{{ doubled }}`. It reads a
// signal, so what shows it runs again when that is written.
fn (mut c Counter) doubled() int {
	return c.count.get() * 2
}
