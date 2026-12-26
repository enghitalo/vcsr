module main

import vcsr { Prop }

@[vcsr.Component]
struct Pair {
	left  Prop[string]
	@type Prop[string]
	size  int = 3
}
