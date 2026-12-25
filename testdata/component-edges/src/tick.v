module main

import vcsr { Prop, Signal }

// Tick is given signals that may be others later: those of the item in its row.
@[vcsr.Component]
struct Tick {
	on   Prop[&Signal[bool]]
	tags Prop[&Signal[[]string]]
}

fn (t &Tick) tag() {
	mut tags := t.tags.get()
	tags.set([...tags.get(), 'tag ${tags.get().len}'])
}
