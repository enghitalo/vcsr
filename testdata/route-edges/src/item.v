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

// name is what the user can write something else for, until the page is of another item.
fn (i &Item) name() string {
	return 'name of ${i.id.get()}'
}

fn (mut i Item) on_mount() {
	say('+${i.id.peek()}')
}

fn (mut i Item) on_destroy() {
	say('-${i.id.peek()}')
}
