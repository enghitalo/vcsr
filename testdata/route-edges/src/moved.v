module main

import vcsr
import vcsr.router

// Moved is a page that sends the user on, once it is there.
@[vcsr.Component]
struct Moved {}

fn (m &Moved) on_mount() {
	router.visit('/items/1', replace: true)
}
