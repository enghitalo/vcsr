// The GENERATED inbox.gen.v on the native mock: of each @if / @else-if / @else
// chain only the branch that holds is in the tree, a row's own bindings and
// handlers are live, and a row that goes away gives back all it took. The same
// behaviour is checked in Chrome by ../check.mjs.
module main

import vcsr.runtime

fn test_only_the_branch_that_holds_is_rendered() {
	mut i := Inbox{}
	v := i.view()
	assert v.count('.status') == 1 && v.text('.status') == 'No new mail.'
	assert v.count('.draft') == 0 && v.count('.sent') == 0
	i.receive()
	assert v.count('.status') == 1 && v.text('.one') == 'One new message.'
	i.receive()
	i.receive()
	assert v.count('.status') == 1 && v.text('.many') == '3 new messages.'
	i.read_all()
	assert v.count('.status') == 1 && v.count('.empty') == 1
}

fn test_a_row_is_placed_where_its_chain_is_in_the_template() {
	mut i := Inbox{}
	v := i.view()
	i.toggle()
	i.send()
	assert v.text('.inbox > :nth-child(2)') == 'No new mail.'
	assert v.count('.inbox > .actions:nth-child(3)') == 1
	assert v.text('.inbox > :nth-child(4)') == 'Sent: 1'
}

fn test_a_row_has_live_bindings_and_a_chain_of_its_own() {
	mut i := Inbox{}
	v := i.view()
	v.dispatch('.toggle', 'click')
	assert v.text('.toggle') == 'Close'
	assert v.count('.draft .hint') == 1 && v.count('.preview') == 0
	v.input('.subject', 'Lunch?')
	assert i.subject.get() == 'Lunch?'
	assert v.count('.hint') == 0 && v.text('.preview') == 'Subject: Lunch?'
	v.input('.subject', '')
	assert v.count('.hint') == 1 && v.count('.preview') == 0
}

fn test_a_new_row_starts_from_the_signals() {
	mut i := Inbox{}
	v := i.view()
	i.toggle()
	v.input('.subject', 'Report')
	i.toggle()
	assert v.count('.draft') == 0
	i.toggle()
	assert v.value_of('.subject') == 'Report' && v.text('.preview b') == 'Report'
}

// Send is a button inside the draft, and closes the draft it is in
fn test_a_handler_can_remove_the_row_it_is_in() {
	mut i := Inbox{}
	v := i.view()
	i.toggle()
	v.input('.subject', 'Bye')
	v.dispatch('.send', 'click')
	assert v.count('.draft') == 0
	assert v.text('.sent') == 'Sent: 1'
	assert i.subject.get() == ''
}

fn test_rows_that_go_away_leave_nothing_behind() {
	mut i := Inbox{}
	mut v := i.view()
	handles := runtime.live_handles()
	listeners := runtime.live_listeners()
	for n in 0 .. 5 {
		i.toggle()
		v.input('.subject', 'draft ${n}')
		i.receive()
		assert runtime.live_handles() > handles
		i.toggle()
		i.read_all()
		assert runtime.live_handles() == handles
		assert runtime.live_listeners() == listeners
		assert i.subject.subscriber_count() == 0
	}
	v.dispose()
	assert runtime.live_listeners() == listeners - 3 // the three buttons
	assert i.unread.subscriber_count() == 0 && i.open.subscriber_count() == 0
}
