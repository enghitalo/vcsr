module main

import vcsr

// Term is a part of a formula.
@[vcsr.Component]
struct Term {
	up    vcsr.Prop[int]
	@type string
}
