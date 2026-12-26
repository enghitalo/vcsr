module main

import vcsr { EmitterOf, Prop }

// Mid has no on_destroy(), and the one in it asks for its props when it leaves.
@[vcsr.Component]
struct Mid {
	name Prop[string]
	tell EmitterOf[string]
}

fn (m Mid) called() string {
	return m.name.get()
}
