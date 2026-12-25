// The routes on the native mock, which must show what Chrome shows (../check.mjs), and leave
// nothing behind.
module main

import os
import vcsr.router
import vcsr.runtime
import vcsr.testdata.steps

fn test_every_step_shows_what_the_browser_shows() {
	mut page := Shell{}
	mut dom := page.view()
	runtime.mount_view(dom, '#app')
	steps.check(dom, os.join_path(@DIR, '..'))!
	dom.dispose()
}

fn test_a_page_that_goes_leaves_nothing_behind() {
	router.visit('/')
	mut page := Shell{}
	mut dom := page.view()
	runtime.mount_view(dom, '#app')
	handles, listeners := runtime.live_handles(), runtime.live_listeners()
	for sel in ['.i7', '.pair', '.docs', '.food', '.i8', '.home'] {
		dom.click(sel)
	}
	assert runtime.live_handles() == handles && runtime.live_listeners() == listeners
	dom.dispose()
}

fn test_a_link_that_is_not_for_this_page_is_not_followed() {
	mut page := Shell{}
	mut dom := page.view()
	runtime.mount_view(dom, '#app')
	at, left := router.path(), router.left_for()
	dom.click('.i7', 'ctrl')
	dom.click('.blank')
	dom.click('.file')
	assert router.path() == at && router.left_for() == left
	dom.dispatch('.held', 'mousedown')
	assert page.kept.get() == 1 && router.path() == at // only a click follows it
	dom.click('.self') // loads the page, in place of this one
	assert router.path() == at && router.left_for() == '/items/5'
	dom.dispose()
}

fn test_what_is_no_page_of_the_app_is_left_to_the_browser() {
	mut page := Shell{}
	mut dom := page.view()
	runtime.mount_view(dom, '#app')
	at := router.path()
	for url in ['/nope', '/items', '/items/7/8', 'https://example.org/items/7', '//example.org/items/7'] {
		router.visit(url)
		assert router.left_for() == url && router.path() == at, url
	}
	router.forward() // to nowhere
	assert router.path() == at
	dom.dispose()
}
