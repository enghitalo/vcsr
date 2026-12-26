module main

import vcsr

// Link has the name of an HTML element that holds nothing.
@[vcsr.Component]
struct Link {
	to   string @[required]
	text vcsr.Prop[string]
}
