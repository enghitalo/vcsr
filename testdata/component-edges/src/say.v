module main

import vcsr
import store { Size }

// Say has a prop of each kind of literal, and fields that are given once.
@[vcsr.Component]
struct Say {
	text  vcsr.Prop[string] = vcsr.prop('nothing')
	size  vcsr.Prop[Size]   = vcsr.prop(Size.small)
	scale vcsr.Prop[f64]    = vcsr.prop(1.0)
	loud  bool
	times int = 1
	mark  string
}

fn (s Say) shown() string {
	text := if s.loud { s.text.get().to_upper() } else { s.text.get() }
	return s.mark + text.repeat(s.times)
}
