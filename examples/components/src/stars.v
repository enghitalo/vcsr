// Stars — how good something is, for reading or for choosing. It keeps nothing: the one who
// uses it has the value, and may listen.
module main

import vcsr { EmitterOf, Prop }

@[vcsr.Component]
struct Stars {
	label    Prop[string]
	value    Prop[int]
	max      int = 5
	readonly bool
	rated    EmitterOf[int]
}
