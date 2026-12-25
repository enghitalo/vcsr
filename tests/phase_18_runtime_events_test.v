// Phase 18 — events and form fields (vcsr.runtime).
//
// The modifiers a template writes decide which events run a handler, the handler can ask
// about the event ($event), and the text of a form field becomes a value of the type its
// signal holds. These pin each of them against the native mock DOM; testdata/form-edges
// puts them together in a page, on the mock and in Chrome.
//
//   v -enable-globals test tests/phase_18_runtime_events_test.v
module main

import os
import vcsr { DomEvent }
import vcsr.testdata.steps
import vcsr.runtime { SlotDesc, Template, View, bind_event_ctx, bind_flag_ctx, bind_value_ctx, typed }

enum Size {
	small
	medium
	large
}

// Place has a text of its own for each value.
enum Place {
	inside
	terrace
}

fn (p Place) str() string {
	return if p == .inside { 'Inside' } else { 'On the terrace' }
}

fn test_a_field_gives_a_value_of_the_type_of_its_signal() {
	assert typed('', ' a b ') == ' a b '
	assert typed(0, '42') == 42
	assert typed(0, '-7') == -7
	assert typed(0, '2.9') == 2
	assert typed(0, '-2.9') == -2
	assert typed(0, '1e3') == 1000 && typed(0, '1E3') == 1000
	assert typed(0, '+7') == 7
	assert typed(i64(0), '9007199254740993') == 9007199254740993 // more digits than an f64 has
	assert typed(u8(0), '200') == 200
	assert typed(f64(0), '0.1') == 0.1
	assert typed(f32(0), '0.5') == f32(0.5)
	assert typed(false, 'true')
	assert !typed(true, 'false')
	assert typed(Size.small, 'large') == .large
	// an <option> has the text of the value, or its name if the template says that
	assert typed(Place.inside, 'On the terrace') == .terrace
	assert typed(Place.inside, 'terrace') == .terrace
}

// a number that is too big for the type is the biggest it can hold, and not another one
fn test_a_number_out_of_reach_is_the_nearest() {
	for far in ['3000000000', '99999999999999999999999', '1e10', '1e400'] {
		assert typed(0, far) == 2147483647, far // 32 bits, as in the browser
		assert typed(0, '-' + far) == -2147483648, far
		assert typed(u32(0), '-' + far) == 0, far
	}
	assert typed(0, '2147483647') == 2147483647 && typed(0, '-2147483648') == -2147483648
	assert typed(i8(0), '128') == 127 && typed(i8(0), '-129') == -128
	assert typed(i16(0), '32768') == 32767 && typed(i16(0), '-32769') == -32768
	assert typed(u8(0), '256') == 255 && typed(u8(0), '-1') == 0
	assert typed(u16(0), '65536') == 65535 && typed(u16(0), '-1') == 0
	assert typed(u32(0), '4294967296') == 4294967295
	assert typed(i64(0), '9223372036854775808') == 9223372036854775807
	assert typed(i64(0), '-9223372036854775809') == i64(-9223372036854775807) - 1
	assert typed(u64(0), '18446744073709551616') == 18446744073709551615
	assert typed(u64(0), '2e19') == 18446744073709551615
	assert typed(uint(0), '4294967296') == 4294967295 && typed(uint(0), '-1') == 0
	assert typed(i32(0), '2147483648') == 2147483647
	assert typed(f64(0), '1e400') == 1.7976931348623157e+308
	assert typed(f64(0), '-1e400') == -1.7976931348623157e+308
	assert typed(f32(0), '1e39') == f32(3.4028234663852886e+38)
	assert typed(f64(0), 'nan') == 0
}

fn test_a_text_that_is_no_value_yet() {
	for text in ['', '-', '.', 'abc'] {
		assert typed(5, text) == 0
		assert typed(f64(5), text) == 0
	}
	assert typed(Size.medium, 'huge') == .medium // it names none: as it was
}

struct Event {
	title string
}

// An app can call a type of its own Event. V 0.5.3 takes one type for another of the same
// name, so none of the modules that a page needs has that name.
fn test_an_app_can_have_its_own_event() {
	mut agenda := vcsr.signal([Event{'Lunch'}])
	agenda.set([Event{'Lunch'}, Event{'Review'}])
	assert agenda.get().map(it.title) == ['Lunch', 'Review']
}

// Pad is a component with one handler, on the <p>:
//
//   <form><p @…="seen << $event"><input value="x"><b>b</b></p></form>
@[heap]
struct Pad {
mut:
	seen  []DomEvent
	inner View
	again []DomEvent // read after `inner` had an event of its own
}

fn pad_event(ctx voidptr) {
	mut p := unsafe { &Pad(ctx) }
	p.seen << runtime.event()
}

fn pad(event string, mods string, keys string) (&Pad, View) {
	p := &Pad{}
	mut ins := Template{
		html:  '<form><p><input value="x"><b>b</b></p></form>'
		slots: [SlotDesc{
			kind: .event
			path: [0]
			name: event
			mods: mods
			keys: keys
		}]
	}.instance()
	bind_event_ctx(mut ins, 0, voidptr(p), pad_event)
	return p, ins.view()
}

fn test_an_event_says_what_happened() {
	p, dom := pad('keydown', '', '')
	dom.press('input', 'ctrl+shift+K')
	assert p.seen == [
		DomEvent{
			name:  'keydown'
			value: 'x'
			key:   'Control'
			ctrl:  true
		},
		DomEvent{
			name:  'keydown'
			value: 'x'
			key:   'Shift'
			ctrl:  true
			shift: true
		},
		DomEvent{
			name:  'keydown'
			value: 'x'
			key:   'K'
			ctrl:  true
			shift: true
		},
	]
	assert runtime.event() == DomEvent{} // no handler is running
}

fn nested(ctx voidptr) {
	mut p := unsafe { &Pad(ctx) }
	p.inner.dispatch('b', 'click')
	p.again << runtime.event()
}

fn test_an_event_inside_another_leaves_it_as_it_was() {
	mut p, inner := pad('click', '', '')
	p.inner = inner
	mut ins := Template{
		html:  '<input value="outer">'
		slots: [SlotDesc{
			kind: .event
			path: []
			name: 'focusin'
		}]
	}.instance()
	bind_event_ctx(mut ins, 0, voidptr(p), nested)
	ins.view().focus('input')
	assert p.seen.map(it.name) == ['click']
	assert p.again.map(it.name + ' ' + it.value) == ['focusin outer']
}

fn test_modifiers_choose_the_events_of_a_handler() {
	// `.once` waits for an event the others let through
	one, one_dom := pad('click', 'once self', '')
	one_dom.click('b') // on what is inside
	assert one.seen.len == 0
	one_dom.click('p')
	one_dom.click('p')
	assert one.seen.len == 1

	held, held_dom := pad('click', 'ctrl alt', '')
	held_dom.click('b', 'ctrl')
	held_dom.click('b', 'alt')
	assert held.seen.len == 0
	held_dom.click('b', 'alt', 'ctrl', 'shift') // others may be down too
	assert held.seen.len == 1

	keys, keys_dom := pad('keydown', '', 'Enter\na')
	for key in ['b', 'Escape', 'a', 'shift+A', 'Enter'] {
		keys_dom.press('input', key)
	}
	assert keys.seen.map(it.key) == ['a', 'A', 'Enter']
}

fn test_a_handler_can_prevent_what_the_browser_does() {
	p, dom := pad('click', 'prevent', '')
	assert !dom.dispatch('b', 'click')
	assert dom.dispatch('b', 'dblclick')
	assert p.seen.len == 1
	_, typing := pad('keydown', 'prevent', 'x')
	for key in ['a', 'x', 'b'] {
		typing.press('input', key)
	}
	assert typing.value_of('input') == 'xab' // the field had an x, and took no other
}

// Task is <label><input type="checkbox" @bind="done"></label><input type="number"
// @bind="hours" :disabled="done"> with its state.
@[heap]
struct Task {
mut:
	done  &vcsr.Signal[bool] = vcsr.signal(false)
	hours &vcsr.Signal[f64]  = vcsr.signal(1.5)
}

fn task_done(ctx voidptr, field voidptr) {
	mut t := unsafe { &Task(ctx) }
	runtime.give_value(field, t.done.get())
}

fn task_set_done(ctx voidptr, v string) {
	mut t := unsafe { &Task(ctx) }
	t.done.set(typed(t.done.peek(), v))
}

fn task_hours(ctx voidptr, field voidptr) {
	mut t := unsafe { &Task(ctx) }
	runtime.give_value(field, t.hours.get())
}

fn task_set_hours(ctx voidptr, v string) {
	mut t := unsafe { &Task(ctx) }
	t.hours.set(typed(t.hours.peek(), v))
}

fn task_is_done(ctx voidptr) bool {
	mut t := unsafe { &Task(ctx) }
	return t.done.get()
}

fn task_view(t &Task) View {
	mut ins := Template{
		html:  '<p><label>done <input type="checkbox"></label><input type="number"></p>'
		slots: [
			SlotDesc{
				kind: .bind
				path: [0, 0]
			},
			SlotDesc{
				kind: .bind
				path: [1]
			},
			SlotDesc{
				kind: .flag
				path: [1]
				name: 'disabled'
			},
		]
	}.instance()
	bind_value_ctx(mut ins, 0, voidptr(t), task_done, task_set_done)
	bind_value_ctx(mut ins, 1, voidptr(t), task_hours, task_set_hours)
	bind_flag_ctx(mut ins, 2, voidptr(t), task_is_done)
	return ins.view()
}

fn test_a_checkbox_and_a_number_follow_their_signals() {
	mut t := &Task{}
	dom := task_view(t)
	assert dom.fields() == ['off', '1.5']
	dom.click('label') // a click on a label is one on its field
	assert t.done.get() && dom.is_on('[type=checkbox]')
	assert dom.html().contains('<input type="number" disabled="">')
	t.done.set(false)
	assert dom.fields() == ['off', '1.5']
	assert dom.html().contains('<input type="number">')
}

// the field shows what the user has typed so far, and the signal what it says
fn test_a_number_stays_as_it_is_being_typed() {
	mut t := &Task{}
	dom := task_view(t)
	dom.input('[type=number]', '')
	assert t.hours.get() == 0
	mut now := []string{}
	for key in ['-', '2', '.', '5', '0'] {
		dom.press('[type=number]', key)
		now << '${dom.value_of('[type=number]')} ${t.hours.get()}'
	}
	assert now == [' 0.0', '-2 -2.0', '-2 -2.0', '-2.5 -2.5', '-2.50 -2.5']
	t.hours.set(3) // from elsewhere: the field shows it
	assert dom.value_of('[type=number]').f64() == 3
}

// controls is <form>, with a field for each way to use one wrongly.
fn controls() View {
	mut ins := Template{
		html: '<form><input type="checkbox" class="box"><input class="fixed" readonly><input class="off" disabled><select><option>a</option><option disabled>b</option><option value="c">1</option><option value="c">2</option></select><input type="number" class="count"><input type="date" class="day"><input type="week" class="week"><input type="time" class="clock"><input type="range" class="level"><input type="radio" class="one"><input type="submit" class="send"><input type="search" class="find"></form>'
	}.instance()
	return ins.view()
}

// two options may have the same value: the browser chooses the first
fn test_choosing_a_value_chooses_one_option() {
	dom := controls()
	dom.input('select', 'c')
	assert [1, 2, 3, 4].map(dom.is_on('option:nth-child(${it})')) == [false, false, true, false]
}

// What a user could not do ends the test there and says why. That is a panic, so each of
// these steps has a run of this program to itself.
const refused = {
	'input .box x':          '`.box` is a checkbox: use check'
	'input .fixed x':        '`.fixed` is read-only'
	'input .off x':          '`.off` is disabled'
	'input .send x':         'nobody can type in `.send`'
	'input .count x':        '`.count` cannot hold "x"'
	'input .day 2026-02-30': '`.day` cannot hold "2026-02-30"'
	'input .level 101':      '`.level` cannot hold "101"'
	'input .week 2025-W53':  '`.week` cannot hold "2025-W53"'
	'input .clock 24:00':    '`.clock` cannot hold "24:00"'
	'input select b':        '`select` has no option "b" to choose'
	'input select d':        '`select` has no option "d" to choose'
	'check .fixed':          '`.fixed` is not a checkbox or a radio button'
	'press .box hyper+a':    '`hyper` is not a key to hold'
	'press .count ArrowUp':  'does not know what `ArrowUp` does to a field of type number'
	'press .day 1':          'does not know what `1` does to a field of type date'
	'press .level Home':     'does not know what `Home` does to a field of type range'
	'press .one ArrowDown':  'does not know what `ArrowDown` does to a field of type radio'
	'press select c':        'does not know what `c` does to a field of type select'
	'press .find ctrl+x':    'does not know what `ctrl+x` does to a text'
	'press .find Escape':    'does not know what `Escape` does to a field of type search'
	'click .gone':           'no element matches `.gone`'
}

fn testsuite_begin() {
	step := os.getenv('VCSR_REFUSED_STEP')
	if step != '' {
		steps.do_step(controls(), step)
		exit(0)
	}
}

fn test_what_a_user_cannot_do_ends_the_test() {
	for step, why in refused {
		os.setenv('VCSR_REFUSED_STEP', step, true)
		run := os.exec([os.executable()])
		assert run.exit_code != 0 && run.output.contains(why), '${step}: ${run.output}'
	}
	os.unsetenv('VCSR_REFUSED_STEP')
}
