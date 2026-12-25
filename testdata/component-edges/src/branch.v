module main

import vcsr

struct Leaf {
	name string
	kids []Leaf
}

// Branch holds components of its own kind: under a @for, so it ends.
@[vcsr.Component]
struct Branch {
	node vcsr.Prop[Leaf]
	path string
}
