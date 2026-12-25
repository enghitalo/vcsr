// The GENERATED todos.gen.v on the native mock: a row per item, in order, with its own
// bindings, handlers and nested list; the rows follow the list by key. The same
// behaviour is checked in Chrome by ../check.mjs, which also sees the elements move.
module main

import vcsr.runtime

// texts is the headline of each row, in order
fn texts(v runtime.View) []string {
	return []string{len: v.count('.todo'), init: v.text('.todo:nth-child(${index + 1}) summary')}
}

fn test_a_row_per_item() {
	mut t := Todos{}
	v := t.view()
	assert texts(v) == ['1. Water the plants', '2. Book the dentist', '3. Bake bread']
	assert v.count('.todo:nth-child(3) .steps li') == 3
	assert v.text('.todo:nth-child(3) .steps li:nth-child(2)') == 'Knead'
	assert v.count('.todo.done') == 1 && v.count('.todo:nth-child(2) .check b') == 1
	assert v.text('.left') == '2 left' && v.count('.empty') == 0
}

fn test_rows_come_and_go() {
	mut t := Todos{}
	v := t.view()
	v.input('.draft', '  Call Ana ')
	v.dispatch('.add', 'click')
	assert texts(v).last() == '4. Call Ana' && v.value_of('.draft') == ''
	v.dispatch('.add', 'click') // nothing typed, nothing added
	assert v.count('.todo') == 4
	v.dispatch('.todo:nth-child(1) .remove', 'click')
	assert texts(v) == ['1. Book the dentist', '2. Bake bread', '3. Call Ana']
}

fn test_a_handler_acts_on_the_item_its_row_shows() {
	mut t := Todos{}
	v := t.view()
	v.dispatch('.sort', 'click')
	assert texts(v) == ['1. Bake bread', '2. Book the dentist', '3. Water the plants']
	v.dispatch('.todo:nth-child(1) .check', 'click')
	assert v.count('.todo:nth-child(1).done') == 1 && v.text('.left') == '1 left'
	v.dispatch('.todo:nth-child(1) .check', 'click')
	assert v.count('.todo:nth-child(1).done') == 0
}

fn test_tabs_are_rows_too() {
	mut t := Todos{}
	v := t.view()
	assert v.text('.tab:nth-child(1)') == 'all' && v.count('.tab.on') == 1
	v.dispatch('.tab:nth-child(3)', 'click')
	assert v.text('.tab.on') == 'done'
	assert texts(v) == ['1. Book the dentist']
	v.dispatch('.todo .check', 'click') // it is not done any more, so it leaves the tab
	assert v.count('.todo') == 0 && v.count('.empty') == 1
}

fn test_a_list_leaves_nothing_behind() {
	mut t := Todos{}
	mut v := t.view()
	handles, listeners := runtime.live_handles(), runtime.live_listeners()
	for _ in 0 .. 3 {
		v.dispatch('.tab:nth-child(2)', 'click')
		v.dispatch('.tab:nth-child(3)', 'click')
		v.dispatch('.tab:nth-child(1)', 'click')
	}
	assert runtime.live_handles() == handles && runtime.live_listeners() == listeners
	v.dispose()
	assert t.items.subscriber_count() == 0 && t.tab.subscriber_count() == 0
}
