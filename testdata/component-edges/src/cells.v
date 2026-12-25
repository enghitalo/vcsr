module main

import vcsr { Prop }

@[vcsr.Component]
struct Cells {
	row Prop[[]int]
}
