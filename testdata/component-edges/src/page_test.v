// The GENERATED code of the components on the native mock, which must show what Chrome
// shows (../check.mjs), and leave nothing behind.
module main

import os
import vcsr.runtime
import vcsr.testdata.steps

fn test_every_step_shows_what_the_browser_shows() {
	mut page := Page{}
	dom := page.view()
	runtime.mount_view(dom, '#app')
	steps.check(dom, os.join_path(@DIR, '..'))!
}

fn test_a_component_can_be_deep_inside_itself() {
	mut page := Page{}
	dom := page.view()
	runtime.mount_view(dom, '#app')
	dom.click('.b-deep')
	assert dom.html().count('class="branch"') == 400
	dom.click('.b-title')
	assert dom.html().contains('two')
}

fn test_the_components_leave_nothing_behind() {
	handles, before := runtime.live_handles(), runtime.live_listeners()
	mut page := Page{}
	mut dom := page.view()
	runtime.mount_view(dom, '#app')
	listeners := runtime.live_listeners()
	reads := page.title.subscriber_count() + page.n.subscriber_count()
	for _ in 0 .. 3 {
		dom.click('.b-alive')
		dom.click('.b-alive')
		dom.click('.b-turn')
	}
	assert runtime.live_listeners() == listeners
	assert page.title.subscriber_count() + page.n.subscriber_count() == reads
	page.said.set('')
	dom.dispose()
	// whoever holds a component goes first, then those it holds
	assert page.said.peek() == ' -a #1 -b -x -x* -y -y* -x -midx'
	assert runtime.live_handles() == handles && runtime.live_listeners() == before
	assert page.title.subscriber_count() == 0 && page.n.subscriber_count() == 0
	assert page.tracks.subscriber_count() == 0 && page.own.n.subscriber_count() == 0
}
