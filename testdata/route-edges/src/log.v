module main

import vcsr { Signal, signal }

const said = signal('')

// log is what the pages say when they come and go.
fn log() &Signal[string] {
	return said
}

fn say(what string) {
	mut l := log()
	l.set(l.peek() + ' ' + what)
}
