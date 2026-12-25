// Saved — the recipes that have a star, in the order that they got it.
module main

import vcsr { Signal }

@[vcsr.Component]
struct Saved {
	kept &Signal[[]string] = kept
}

fn (s &Saved) dishes() []Dish {
	mut out := []Dish{}
	for id in s.kept.get() {
		out << dishes.filter(it.id == id)
	}
	return out
}
