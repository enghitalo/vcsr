module main

import vcsr { Prop, Signal, signal }

@[vcsr.Component]
struct Item {
	id Prop[string]
mut:
	note &Signal[string] = signal('')
}

fn (i &Item) next() string {
	return '/items/${i.id.get().int() + 1}'
}

fn (mut i Item) on_mount() {
	say('+${i.id.peek()}')
}

fn (mut i Item) on_destroy() {
	say('-${i.id.peek()}')
}
