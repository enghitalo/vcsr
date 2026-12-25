// Counter — LOGIC only. The template is counter.html and the styles are
// counter.css; vcsr pairs them by basename and generates counter.gen.v with the
// view()/style() implementations. There is no $vui/$css here (no V changes).
module main

import vcsr { Signal, signal }

// @[vcsr.Component] marks the struct vcsr generates view() and style() for (see
// counter.gen.v). There is nothing to embed.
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

// `doubled` is exposed to the template as a computed value. vcsr resolves
// `{{ doubled }}` to this method and memoizes it. It reads a signal (get()
// subscribes the calling effect), so the receiver is mut.
fn (mut c Counter) doubled() int {
	return c.count.get() * 2
}
