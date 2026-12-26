// The page of testdata/route-edges: links, and what they lead to.
module main

import vcsr { Signal, signal }
import vcsr.router

@[vcsr.Component]
struct Shell {
mut:
	kept     &Signal[int]    = signal(0)
	is_open  &Signal[bool]   = signal(router.path() != '/shut') // else there is no place for the pages
	has_link &Signal[bool]   = signal(true)
	has_text &Signal[bool]   = signal(true)
	url      &Signal[string] = signal('')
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

// go visits what the user typed.
fn (mut s Shell) go() {
	router.visit(s.url.get())
}

// enter visits a page before there is a place for it.
fn (mut s Shell) enter() {
	router.visit('/items/3')
	s.is_open.set(true)
}

// back_and_on goes back after all, as the browser does it when this is over.
fn (mut s Shell) back_and_on() {
	router.back()
	router.visit('/items/9')
}

// leave goes to where the app has no page.
fn (mut s Shell) leave(replace bool) {
	router.visit('/nothing/here', replace: replace)
}
