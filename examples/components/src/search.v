// Search — a field that writes a signal of the one who uses it: both have the same text.
module main

import vcsr { Signal }

@[vcsr.Component]
struct Search {
	label string
mut:
	text &Signal[string]
}
