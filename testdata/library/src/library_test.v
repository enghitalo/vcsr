// The lines of the page that are the same everywhere, on the native mock. Chrome checks the
// same ones (../check.mjs), and those that depend on the page.
module main

import os
import vcsr.router

fn test_the_library_says_here_what_it_says_in_the_browser() {
	mut l := Library{}
	dom := l.view()
	lines := os.read_lines(os.join_path(@DIR, '..', 'lines.txt'))!
	assert lines.len == 9
	for i, line in lines {
		assert dom.text('dd:nth-child(${2 * i + 2})') == line
	}
}

fn test_an_app_with_no_routes_has_an_address() {
	mut l := Library{}
	dom := l.view()
	dom.input('.find', 'a & b')
	assert router.query('q') == 'a & b' && dom.value_of('.find') == 'a & b'
	dom.click('.other')
	assert router.query('q') == 'other' && dom.value_of('.find') == 'other'
	router.back()
	assert dom.value_of('.find') == 'a & b' && router.left_for() == ''
	router.visit('/other')
	assert router.left_for() == '/other' && router.path() == '/'
}
