// User — what the browser does by itself when a user clicks, types or presses a key. The
// native test (user_test.v) and the Chrome check (../check.mjs) do the steps of
// ../steps.txt on the page and compare what it shows after each with ../renders.txt, so
// what a native test does with View.click, input, check and press is what a user would see.
module main

import vcsr { Signal, signal }
import vcsr.runtime

@[vcsr.Component]
struct User {
mut:
	text  &Signal[string] = signal('')
	first &Signal[string] = signal('a')
	few   &Signal[int]    = signal(1)
	echo  &Signal[string] = signal('')
	half  &Signal[f64]    = signal(0.5)
	on    &Signal[bool]   = signal(false)
	near  &Signal[bool]   = signal(true)
	here  &Signal[bool]   = signal(true)
	open  &Signal[bool]   = signal(true)
	log   &Signal[string] = signal('')
}

fn (mut u User) say(s string) {
	u.log.set((u.log.get() + ' ' + s).trim_space())
}

fn (mut u User) at_most_five(v string) {
	u.few.set(if v.int() > 5 { 5 } else { v.int() })
}

// leave takes the button that was clicked off the page. That blurs it, so handlers of
// another event run in the middle of this one.
fn (mut u User) leave() {
	u.here.set(false)
	u.say('then ' + runtime.event().name)
}
