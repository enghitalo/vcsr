// The GENERATED lists.gen.v on the native mock: after each command of ../steps.txt the
// page is the markup of the same line of ../renders.txt, which is what Chrome shows
// (../check.mjs). Write renders.txt anew with RENDERS=1 make test, and read the diff.
module main

import os
import vcsr.runtime

const dir = os.join_path(@DIR, '..')

fn lines(file string) []string {
	return os.read_lines(os.join_path(dir, file)) or { panic(err) }
}

fn test_every_step_renders_as_in_the_browser() {
	mut l := Lists{}
	dom := l.view()
	mut now := [dom.html()]
	for step in lines('steps.txt') {
		dom.input('.run', step)
		now << dom.html()
	}
	if os.getenv('RENDERS') != '' {
		os.write_lines(os.join_path(dir, 'renders.txt'), now)!
	}
	want := lines('renders.txt')
	assert now.len == want.len
	for i, html in now {
		assert html == want[i], 'after ${i} steps'
	}
}

fn test_every_source_follows_its_signals() {
	mut l := Lists{}
	dom := l.view()
	assert dom.text('.sources') == 'tu' + 'tuewed' + 'montuewed' + 'xy' + '13' + '123' + 'onethreetwo' + 'pq' + 'u' + '27' + 'truefalse'
	l.tags.set(['z'])
	l.n.set(3)
	l.order([3, 2])
	l.say('said')
	l.open.set(false)
	assert dom.text('.sources') == 'z' + 'tuewed' + 'montuewed' + 'xy' + '3' + '2345' + 'threetwo' + 'pq' + 'usaid' + '37' + 'falsefalse'
}

fn test_a_click_in_a_nested_row_sees_every_loop() {
	mut l := Lists{}
	dom := l.view()
	dom.dispatch('.posts article:nth-child(1) p:nth-child(2) b:nth-child(2)', 'click')
	assert l.log.get() == 'Hello/ann/1 00'
	dom.input('.run', 'posts')
	dom.dispatch('.posts article:nth-child(2) p:nth-child(2) b:nth-child(2)', 'click')
	assert l.log.get() == 'Hello/ann/1 10' // the row moved, and its index with it
}

fn test_rows_keep_their_elements() {
	mut l := Lists{}
	dom := l.view()
	dom.input('.moving [title=one] input', 'typed')
	for step in ['order 3 1', 'order 1 2 3', 'order 7 2 3 6 1 4 5'] {
		dom.input('.run', step)
		assert dom.value_of('.moving [title=one] input') == 'typed'
	}
	dom.input('.run', 'order 2')
	dom.input('.run', 'order 1 2') // another row
	assert dom.value_of('.moving li:nth-child(1) input') == ''
}

fn test_two_way_binding_to_a_signal_of_the_item() {
	mut l := Lists{}
	dom := l.view()
	dom.input('.notes input:nth-child(2)', 'typed')
	assert l.notes.get()[1].text.get() == 'typed'
	assert dom.text('.notes') == 'n1typed'
	// where only V knows the type of the item, and so that of the signal
	dom.input('.posts article:nth-child(2) .stars', '4')
	assert l.posts.get()[1].stars.get() == 4
}

fn test_the_same_lists_hold_the_same_handles() {
	mut l := Lists{}
	mut dom := l.view()
	mut handles := []int{}
	mut listeners := []int{}
	for _ in 0 .. 3 {
		for step in lines('steps.txt') {
			dom.input('.run', step)
		}
		for step in ['order 1 2 3', 'tags t u', 'n 2'] {
			dom.input('.run', step)
		}
		handles << runtime.live_handles()
		listeners << runtime.live_listeners()
	}
	assert handles == [handles[0], handles[0], handles[0]]
	assert listeners == [listeners[0], listeners[0], listeners[0]]
	dom.dispose()
	assert l.tasks.subscriber_count() == 0 && l.tags.subscriber_count() == 0
}
