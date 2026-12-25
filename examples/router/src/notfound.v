// NotFound — for an address that no other route takes, and a recipe that is not there.
module main

import vcsr
import vcsr.router

@[vcsr.Component]
struct NotFound {}

fn (n &NotFound) path() string {
	return router.path()
}
