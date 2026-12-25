module main

import vcsr
import vcsr.router

// Old is a page that has another address now, and says so while it is being made.
@[vcsr.Component]
struct Old {}

fn (o &Old) gone() string {
	router.visit('/docs/long#place', replace: true)
	return 'gone'
}
