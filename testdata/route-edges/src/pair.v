module main

import vcsr { Prop }

@[vcsr.Component]
struct Pair {
	left  Prop[string]
	right Prop[string]
	size  int = 3
}
