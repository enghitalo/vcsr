// Form fields on the native mock: what one holds. The browser keeps it apart from the
// attributes, which only say how a field starts, so html() does not show it: see
// View.value_of, View.is_on and View.fields. How a user changes a field is in
// user_notd_wasm_browser.v.
module runtime

import strconv
import time

// FormField is what a form field holds once that is no longer what its attributes say.
struct FormField {
mut:
	text   ?string     // the text in it, as it was typed or given
	on     ?bool       // a checkbox or a radio button is on; an <option> is chosen
	blank  bool        // a <select> that shows nothing: it has no option of the value it was given
	value  ?GivenValue // what :value gave it
	bind   ?GivenValue // what @bind gave it
	flag   ?bool       // whether :checked said that it is on
	kept   bool        // its signal has what the user typed in it, who has not left it yet
	before ?string     // what it held before the user typed, until they are done with it
	last   bool        // of the radio buttons of its group, it had the focus last
}

// GivenValue is what a binding makes a field hold.
struct GivenValue {
	text   string
	name   string // another text that says the same: see name_of
	number bool
}

// one_line are the kinds of <input> that hold a line of text, and moments those that hold a
// date or a time.
const one_line = ['text', 'search', 'tel', 'url', 'email', 'password']
const moments = ['date', 'month', 'week', 'time', 'datetime-local']

// in_attribute are the kinds of <input> whose value is their `value` attribute, whatever
// sets it: nobody types in them.
const in_attribute = ['hidden', 'submit', 'reset', 'button', 'image', 'checkbox', 'radio']

// with_value are the elements that `$event.value` is read from.
const with_value = ['input', 'select', 'textarea', 'button', 'option']

// limits are the attributes that change what a field can hold.
const limits = ['type', 'min', 'max', 'step']

// kind is what sort of field the node is: the type of an <input> (`text`, if HTML has no
// such type), `select`, `textarea`, or '' for an element that is not one.
fn (n &Node) kind() string {
	if n.tag != 'input' {
		return if n.tag in ['select', 'textarea'] { n.tag } else { '' }
	}
	typ := (n.attrs['type'] or { 'text' }).to_lower()
	return if typ in ['number', 'range', 'color', 'file'] || typ in one_line || typ in moments
		|| typ in in_attribute {
		typ
	} else {
		'text'
	}
}

fn (n &Node) is_box() bool {
	return n.kind() in ['checkbox', 'radio']
}

// holds is node.value in the browser.
fn (n &Node) holds() string {
	if n.tag == 'select' {
		option := n.chosen() or { return '' }
		return option.holds()
	}
	return n.makes_of(n.field.text or {
		match true {
			n.tag == 'textarea' { n.text_content() }
			'value' in n.attrs { n.attrs['value'] }
			n.tag == 'option' { n.text_content().fields().join(' ') }
			n.is_box() { 'on' }
			else { '' }
		}
	})
}

// makes_of is the value of the field with `text` in it.
fn (n &Node) makes_of(text string) string {
	kind := n.kind()
	return match true {
		kind == 'range' { n.within_range(text) }
		kind == 'number' { number_in(text) }
		kind == 'color' { color_in(text) }
		kind in moments { moment_in(kind, text) }
		kind in ['email', 'url'] { on_one_line(text).trim_space() }
		kind in one_line { on_one_line(text) }
		else { text }
	}
}

fn on_one_line(text string) string {
	return text.replace_each(['\r', '', '\n', ''])
}

// is_on is node.checked, or node.selected, in the browser.
fn (n &Node) is_on() bool {
	return n.field.on or { 'checked' in n.attrs || 'selected' in n.attrs }
}

// chosen is the option a <select> shows: the last that is on, or the first it can. One that
// is a list shows none by itself, and with `multiple` its value is the first that is on.
fn (n &Node) chosen() ?&Node {
	options := n.all(['option'])
	on := options.filter(it.is_on())
	if on.len > 0 {
		return if 'multiple' in n.attrs { on[0] } else { on.last() }
	}
	if n.field.blank || 'multiple' in n.attrs || (n.attrs['size'] or { '1' }).int() > 1 {
		return none
	}
	can := options.filter(!it.is_disabled())
	return if can.len > 0 { can[0] } else { none }
}

// within_range is the value a range has for `v`: between its ends, at one of its steps.
fn (n &Node) within_range(v string) string {
	low := (n.attrs['min'] or { '0' }).f64()
	most := (n.attrs['max'] or { '100' }).f64()
	high := if most < low { low } else { most }
	step := (n.attrs['step'] or { '1' }).f64()
	mut x := if is_number(v) { v.f64() } else { low + (high - low) / 2 }
	x = if x > high { high } else { x }
	x = if x < low { low } else { x }
	if step > 0 {
		x = low + f64(i64((x - low) / step + 0.5)) * step
		x = if x > high { x - step } else { x }
	}
	return '${x:.9f}'.trim_right('0').trim_string_right('.')
}

// number_in is the value of a number field with `text` in it, which the user may not have
// finished: `1.` is 1, and `-` is nothing yet.
fn number_in(text string) string {
	v := text.trim_string_left('+').trim_string_right('.')
	return if is_number(v) { v } else { '' }
}

// is_number reports whether `v` is a number as a field writes one: `-1.5`, `.5`, `1e3`.
// V also takes `+1`, `1.`, `1_000` and `nan` for one.
fn is_number(v string) bool {
	if v == '' || v[0] == `+` || v.ends_with('.') || !v.bytes().all(is_number_char(it)) {
		return false
	}
	strconv.atof64(v) or { return false }
	return true
}

fn is_number_char(c u8) bool {
	return c.is_digit() || c in [`.`, `-`, `+`, `e`, `E`]
}

// number_of is Number(text) in the browser, where no text at all is 0. It is none for a
// text that is no number.
fn number_of(text string) ?f64 {
	t := text.trim_space()
	if t == '' {
		return 0
	}
	if t.len > 2 && t[0] == `0` && t[1] in [`x`, `X`, `b`, `B`, `o`, `O`] {
		return f64(strconv.parse_uint(t, 0, 64) or { return none })
	}
	v := number_in(t)
	return if v == '' { none } else { v.f64() }
}

// color_in is the value of a color field with `text` in it. The browser knows other ways to
// write a color; the mock takes them for black.
fn color_in(text string) string {
	is_hex := text.len == 7 && text[0] == `#` && text[1..].bytes().all(it.is_hex_digit())
	return if is_hex { text.to_lower() } else { '#000000' }
}

// clocks are the ways to write a time of the day, with zeros for the digits.
const clocks = ['00:00', '00:00:00', '00:00:00.0', '00:00:00.00', '00:00:00.000']

// moment_in is the value of a date or time field with `text` in it: nothing, if there is no
// such moment.
fn moment_in(kind string, text string) string {
	if kind == 'datetime-local' {
		day, clock := text.replace(' ', 'T').split_once('T') or { return '' }
		if moment_in('date', day) == '' || moment_in('time', clock) == '' {
			return ''
		}
		// it is written without the zeros that say nothing
		short := if clock.contains('.') { clock.trim_right('0').trim_right('.') } else { clock }
		return day + 'T' + if short.len == 8 { short.trim_string_right(':00') } else { short }
	}
	shape := text.bytes().map(if it.is_digit() { u8(`0`) } else { it }).bytestr()
	n := text.split_any('-W:.').map(it.int())
	is_one := match kind {
		'date' {
			shape == '0000-00-00' && n[0] > 0 && n[2] > 0
				&& n[2] <= time.days_in_month(n[1], n[0]) or { 0 }
		}
		'month' {
			shape == '0000-00' && n[0] > 0 && n[1] > 0 && n[1] <= 12
		}
		'week' {
			shape == '0000-W00' && n[0] > 0 && n[2] > 0 && n[2] <= weeks_in(n[0])
		}
		else {
			shape in clocks && n[0] < 24 && n[1] < 60 && (n.len == 2 || n[2] < 60)
		}
	}
	return if is_one { text } else { '' }
}

// weeks_in is how many weeks a year has: 53 if its first day or its last one is a Thursday.
fn weeks_in(year int) int {
	return if 4 in [time.day_of_week(year, 1, 1), time.day_of_week(year, 12, 31)] { 53 } else { 52 }
}

// says reports whether what a field, or an option, holds stands for the value: a number has
// several texts.
fn (v GivenValue) says(n &Node) bool {
	text := n.holds()
	if text == v.text || (v.name != '' && text == v.name) {
		return true
	}
	if !v.number && n.kind() != 'number' {
		return false
	}
	given := number_of(v.text) or { return false }
	held := number_of(text) or { return false }
	return held == given
}

// put is node.value = v.text in the browser: the field holds as much of it as it can.
fn (mut n Node) put(v GivenValue) {
	kind := n.kind()
	if kind == 'select' {
		n.pick(v)
	} else if kind in in_attribute {
		n.attrs['value'] = v.text
	} else if kind == 'number' {
		n.field.text = if is_number(v.text) { v.text } else { '' }
	} else {
		n.field.text = v.text
		n.field.text = n.holds()
	}
}

// pick chooses the option of a <select> that has the value: of several, the one that is
// chosen already, or else the first. If none has it, the <select> shows nothing.
fn (mut n Node) pick(v GivenValue) {
	options := n.all(['option'])
	mut to := options.filter(v.says(it))
	if now := n.chosen() {
		if v.says(now) {
			to = [now]
		}
	}
	n.field.blank = to.len == 0
	for o in options {
		mut option := unsafe { o }
		option.field.on = to.len > 0 && voidptr(o) == voidptr(to[0])
	}
}

// turn is node.checked = on: of the radio buttons of a group, one is on at most.
fn (mut n Node) turn(on bool) {
	changes := on != n.is_on()
	for r in n.group() {
		mut other := unsafe { r }
		if on {
			other.field.on = false
		}
		if changes {
			other.field.last = false
		}
	}
	n.field.on = on
}

// choose is node.selected = on for an <option>: the others of its <select> go off, unless
// it can have several.
fn (mut n Node) choose(on bool) {
	mut sel := n.closest(['select'])
	if sel != unsafe { nil } && on != n.is_on() {
		sel.field.blank = false
		if on && 'multiple' !in sel.attrs {
			for o in sel.all(['option']) {
				mut other := unsafe { o }
				other.field.on = false
			}
		}
	}
	n.field.on = on
}

// group is the radio buttons that go off when this one goes on: those of its name, in
// its form.
fn (n &Node) group() []&Node {
	name := n.attrs['name'] or { '' }
	if n.kind() != 'radio' || name == '' {
		return []
	}
	form := n.form()
	return n.top().all(['input']).filter(it.kind() == 'radio' && it.attrs['name'] == name
		&& voidptr(it.form()) == voidptr(form))
}

// form is the <form> a field or a button belongs to: the one it names, or the one it is
// in; nil if there is none.
fn (n &Node) form() &Node {
	id := n.attrs['form'] or { return n.closest(['form']) }
	named := n.top().all(['form']).filter(it.attrs['id'] == id)
	return if named.len > 0 { named[0] } else { unsafe { nil } }
}

// controls is what belongs to a <form>, in document order.
fn (form &Node) controls() []&Node {
	return form.top().all(['button', 'input', 'select', 'textarea']).filter(voidptr(it.form()) == voidptr(form))
}

// give is what a binding does (see give_value): the field holds the value, or is on if the
// value says so. `how` is the bits of bind.v.
fn (mut n Node) give(v GivenValue, how int) {
	if how & how_bound != 0 {
		n.field.bind = v
	} else {
		n.field.value = v
	}
	again := how & how_again != 0
	if n.is_typing() && (how & how_typed != 0 || v.says(n)) {
		n.field.kept = true
	} else if n.is_typing() || !((n.field.kept && again) || n.waits()) {
		n.show()
	}
}

// waits reports whether what a binding gives a box has to wait: while a click turns a box,
// until it is over. By then the box is given what its bindings said last (see settle).
fn (n &Node) waits() bool {
	on := vcsr_now.clicked
	if !n.is_box() || on == unsafe { nil } || !on.is_box() {
		return false
	}
	vcsr_late << n
	return true
}

// show gives the field its value again, if a binding gave it one: when what it can hold
// changed, it may be able to hold it now.
fn (mut n Node) show() {
	if v := n.field.value {
		n.put(v)
	}
	if v := n.field.bind {
		match n.kind() {
			'checkbox' { n.turn(v.text == 'true') }
			'radio' { n.turn(v.says(n)) }
			else { n.put(v) }
		}
	}
}

// show_again is show, but for a text that the user is typing.
fn (mut n Node) show_again() {
	if !n.field.kept || n.kind() == 'range' {
		n.show()
	}
}

// correct is what happens when the user is done with a text: if it says something else than
// the signal that got it (`2.5`, to an int), the field shows the signal's.
fn (mut n Node) correct() {
	given := n.field.bind or { n.field.value or { return } }
	if n.field.kept && !given.says(n) {
		n.show()
	}
}

// is_typing reports whether handlers are running for a text the user is typing in the field.
fn (n &Node) is_typing() bool {
	return voidptr(vcsr_now.typing) == voidptr(n) && !n.is_box()
}

// show_select is show_again for the <select> the node is in, if it is in one.
fn (n &Node) show_select() {
	mut sel := n.closest(['select'])
	if sel != unsafe { nil } {
		sel.show_again()
	}
}

// set_flag is a boolean attribute: there, or not. Where it only says how the element
// starts, its property is what counts, as in the host.
fn (mut n Node) set_flag(name string, on bool) {
	match true {
		name == 'checked' && n.tag == 'input' {
			n.field.flag = on
			if !n.waits() {
				n.turn(on)
			}
		}
		name == 'selected' && n.tag == 'option' {
			n.choose(on)
		}
		name == 'muted' && n.tag in ['audio', 'video'],
		name == 'indeterminate' && n.tag == 'input' {
		}
		on {
			n.attrs[name] = ''
		}
		else {
			n.attrs.delete(name)
		}
	}
}
