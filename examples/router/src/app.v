// App — what is around every page: the links, which know where the user is, and the place
// where the pages go.
module main

import vcsr { Signal }
import vcsr.router

@[vcsr.Component]
struct App {
	kept &Signal[[]string] = kept
}

fn (a &App) here(path string) bool {
	return router.path() == path
}
