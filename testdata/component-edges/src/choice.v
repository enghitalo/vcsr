module main

import vcsr { Prop }

@[vcsr.Component]
struct Choice {
	value Prop[string]
}
