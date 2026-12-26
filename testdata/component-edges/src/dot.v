module main

import vcsr { Prop }

// Dot is a part of a picture: its root only exists inside an <svg>.
@[vcsr.Component]
struct Dot {
	x Prop[int]
}
