module main

import vcsr { EmitterOf, Prop }

// Names is a list by another name.
type Names = []string

// Guest hands its name on, and says goodbye only by the Life in it. Nobody reads `spare`
// while there is no guest at its place.
@[vcsr.Component]
struct Guest {
	name  Prop[string]
	all   Prop[Names]
	has   Prop[bool]
	spare Prop[string]
	tell  EmitterOf[string]
}

fn (mut g Guest) on_destroy() {}

fn (g Guest) label() string {
	return g.name.get() + ' of ' + g.all.get().len.str()
}
