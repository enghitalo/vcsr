// The lines of the page that are the same everywhere, on the native mock. Chrome checks the
// same ones (../check.mjs), and those that depend on the page.
module main

import os

fn test_the_library_says_here_what_it_says_in_the_browser() {
	mut l := Library{}
	dom := l.view()
	lines := os.read_lines(os.join_path(@DIR, '..', 'lines.txt'))!
	assert lines.len == 8
	for i, line in lines {
		assert dom.text('dd:nth-child(${2 * i + 2})') == line
	}
}
