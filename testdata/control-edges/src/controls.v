// Controls — what a button, a label, a form and a field do by themselves when a user gets to
// them with the mouse or with a key, also when they are disabled. The native test
// (controls_test.v) and the Chrome check (../check.mjs) do the steps of ../steps.txt on the
// page and compare what it shows after each with ../renders.txt.
module main

import vcsr { Signal, signal }

@[vcsr.Component]
struct Controls {
mut:
	code &Signal[string] = signal('AB')
	pick &Signal[string] = signal('')
	busy &Signal[bool]   = signal(false)
	log  &Signal[string] = signal('')
}

fn (mut c Controls) say(s string) {
	c.log.set((c.log.get() + ' ' + s).trim_space())
}
