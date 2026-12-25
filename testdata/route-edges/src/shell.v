// The page of testdata/route-edges: links, and what they lead to.
module main

import vcsr { Signal, signal }
import vcsr.router

@[vcsr.Component]
struct Shell {
mut:
	kept &Signal[int] = signal(0)
}

// address is all that the page knows of its address.
fn (s &Shell) address() string {
	return '${router.path()} q=${router.query('q')} r=${router.query('r')}'
}

fn (s &Shell) is(path string) bool {
	return router.path() == path
}

fn (s &Shell) said() string {
	return '${s.kept.get()}${log().get()}'
}

fn (mut s Shell) keep() {
	s.kept.update(fn (n int) int {
		return n + 1
	})
}

fn (mut s Shell) visit() {
	router.visit('/items/3?q=visited')
}

fn (mut s Shell) replace() {
	router.visit('?q=replaced', replace: true)
}

fn (mut s Shell) back() {
	router.back()
}

// leave goes to where the app has no page.
fn (mut s Shell) leave(replace bool) {
	router.visit('/nothing/here', replace: replace)
}
