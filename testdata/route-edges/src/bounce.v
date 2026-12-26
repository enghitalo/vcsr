module main

import vcsr
import vcsr.router

// Bounce is the page of two addresses, and each sends the user to the other: a mistake, which
// must not take the page down.
@[vcsr.Component]
struct Bounce {}

fn (b &Bounce) on_mount() {
	router.visit(if router.path() == '/ping' { '/pong' } else { '/ping' }, replace: true)
}
