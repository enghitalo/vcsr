// What a user does on the native mock: click, type, choose, press a key. Each does what
// Chrome does then beside running the handlers (the focus moves, a field changes, Enter
// sends a form), so a native test says what the user did, as a browser test does:
//
//	dom.input('.name', 'Ana')
//	dom.press('.name', 'Enter')
//
// View.dispatch (query_notd_wasm_browser.v) fires one event and nothing else. What the
// mock does not do: lay the page out (a hidden button can be clicked), check a form
// beyond `required`, or move the text cursor (typing adds to the end). A <details>
// says that it opened or closed only when the user did it. A key that would change a field
// in a way the mock does not know, as an arrow does a <select>, ends the test: use input.
module runtime

import vcsr
import vcsr.router

__global (
	vcsr_selected bool // the text of the focused field is selected: typing replaces it
	vcsr_late     []&Node // the boxes that a binding wrote to while a click was turning them
)

// click clicks the first element that matches `sel`, with the keys `held` down: `ctrl`,
// `shift`, `alt` or `meta`. A button that is disabled gets no click.
pub fn (v View) click(sel string, held ...string) {
	settle(true)
	click(v.find(sel), held)
	settle(false)
}

// input types `value` into the first element that matches `sel` in place of what it
// holds, or chooses the option of a <select> that has that value.
pub fn (v View) input(sel string, value string) {
	settle(true)
	mut n := v.usable(sel)
	kind := n.kind()
	if n.is_box() {
		panic('vcsr: `${sel}` is a ${kind}: use check')
	}
	if kind in in_attribute || kind in ['', 'file'] {
		panic('vcsr: nobody can type in `${sel}`')
	}
	if 'readonly' in n.attrs {
		panic('vcsr: `${sel}` is read-only')
	}
	if kind == 'select' && n.all(['option']).all(it.holds() != value || it.is_disabled()) {
		panic('vcsr: `${sel}` has no option "${value}" to choose in ${v.html()}')
	}
	text := match true {
		kind == 'color' { value.to_lower() }
		kind in one_line { value.replace('\n', ' ') }
		else { value }
	}
	if (kind == 'number' && number_of(text) == none)
		|| ((kind in moments || kind in ['color', 'range']) && n.makes_of(text) != text) {
		panic('vcsr: `${sel}` cannot hold "${value}"')
	}
	focus(n)
	n.type_text(text)
	settle(false)
}

// check turns the checkbox or the radio button that matches `sel` on, if it is off.
pub fn (v View) check(sel string) {
	v.set_box(sel, true)
}

// uncheck turns the checkbox that matches `sel` off, if it is on.
pub fn (v View) uncheck(sel string) {
	v.set_box(sel, false)
}

// press presses a key while the first element that matches `sel` has the focus: `a`,
// `Enter`, `Space` or, with others held, `ctrl+shift+k`.
pub fn (v View) press(sel string, key string) {
	settle(true)
	focus(v.usable(sel))
	last := if key.ends_with('+') { '+' } else { key.all_after_last('+') }
	main := if last == 'Space' { ' ' } else { last }
	mut held := []string{}
	for k in key[..key.len - last.len].split('+').filter(it != '') {
		held << k
		press_key('keydown', held_key(k), held)
	}
	on := vcsr_focused
	down := press_key('keydown', main, held)
	if down {
		do_key(main, held)
	}
	up := press_key('keyup', main, held)
	// the space bar clicks when it comes up, and does nothing to a radio button that is on
	if main == ' ' && down && up && on != unsafe { nil } && voidptr(on) == voidptr(vcsr_focused)
		&& on.is_button() && !(on.kind() == 'radio' && on.is_on()) {
		run_click(on, [])
	}
	for held.len > 0 {
		press_key('keyup', held_key(held.pop()), held)
	}
	settle(false)
}

// settle is what happens between two things a user does: the browser goes back, if the page
// asked for that, a box shows what its bindings gave it during the click that turned it, and a
// field that was disabled loses the focus. Another thing starts then, or not.
fn settle(starts bool) {
	router.busy(false)
	for n in vcsr_late {
		mut box := unsafe { n }
		if on := box.field.flag {
			box.turn(on)
		}
		box.show()
	}
	vcsr_late = []
	if vcsr_focused != unsafe { nil } && vcsr_focused.is_disabled() {
		blur()
	}
	router.busy(starts)
}

// usable is the first element that matches `sel`, which must not be disabled.
fn (v View) usable(sel string) &Node {
	n := v.find(sel)
	if n.is_disabled() {
		panic('vcsr: `${sel}` is disabled')
	}
	return n
}

fn (v View) set_box(sel string, on bool) {
	n := v.usable(sel)
	if !n.is_box() {
		panic('vcsr: `${sel}` is not a checkbox or a radio button')
	}
	if n.is_on() != on {
		v.click(sel)
	}
}

// is_disabled reports whether the node is a control that is disabled, or is in a <fieldset>
// (or an <optgroup>) that is. What is in the first <legend> of a <fieldset> is not.
fn (n &Node) is_disabled() bool {
	is_option := n.tag in ['option', 'optgroup']
	if n.tag !in ['button', 'input', 'select', 'textarea', 'fieldset'] && !is_option {
		return false
	}
	mut cur := unsafe { n }
	for cur != unsafe { nil } {
		if 'disabled' in cur.attrs && (voidptr(cur) == voidptr(n) || cur.tag == if is_option {
			'optgroup'
		} else {
			'fieldset'
		}) {
			return true
		}
		up := cur.parent
		if cur.tag == 'legend' && up != unsafe { nil } && up.tag == 'fieldset' && cur.is_first() {
			cur = up
		}
		cur = cur.parent
	}
	return false
}

// is_button reports whether the user clicks the node: the space bar does then, too.
fn (n &Node) is_button() bool {
	return n.tag == 'button' || n.opens() || n.is_box()
		|| n.kind() in ['button', 'submit', 'reset', 'image']
}

// opens reports whether the node is what the user clicks to open a <details>: its first
// <summary>.
fn (n &Node) opens() bool {
	return n.tag == 'summary' && n.parent != unsafe { nil } && n.parent.tag == 'details'
		&& n.is_first()
}

// is_first reports whether no child of its parent before the node has its tag.
fn (n &Node) is_first() bool {
	return voidptr(n.parent.children.filter(it.tag == n.tag)[0]) == voidptr(n)
}

// is_typed_in reports whether the node is a field the user types a text in.
fn (n &Node) is_typed_in() bool {
	return n.kind() in one_line || n.kind() in ['number', 'textarea']
}

// does is what a button is for: `submit`, `reset`, or '' for any other node.
fn (n &Node) does() string {
	kind := if n.tag == 'button' { (n.attrs['type'] or { '' }).to_lower() } else { n.kind() }
	return match true {
		kind == 'reset' { 'reset' }
		kind in ['submit', 'image'] { 'submit' }
		n.tag == 'button' && kind != 'button' { 'submit' } // also of a type that HTML has not
		else { '' }
	}
}

fn (n &Node) takes_focus() bool {
	return !n.is_disabled() && n.kind() != 'hidden'
		&& (n.tag in ['button', 'input', 'select', 'textarea'] || n.opens() || 'tabindex' in n.attrs
			|| (n.tag == 'a' && 'href' in n.attrs))
}

// takes_tab reports whether the Tab key can go to the node, as far as the node says.
fn (n &Node) takes_tab() bool {
	return n.takes_focus() && (n.attrs['tabindex'] or { '0' }).int() >= 0
}

// is_tab_stop reports whether the Tab key stops at the node. Of a group of radio buttons one
// is a stop: the one that is on or, if none is, the one that had the focus last.
fn (n &Node) is_tab_stop() bool {
	group := n.group()
	if !n.takes_tab() {
		return false
	}
	return if group.any(it.is_on() && it.takes_tab()) {
		n.is_on()
	} else {
		n.field.last || !group.any(it.field.last)
	}
}

// click is the mouse on `target`: it goes down there, which moves the focus, and up, and
// then the click runs, unless a handler took what was clicked off the page.
fn click(target &Node, held []string) {
	page := target.top()
	down := run_path(event_path(target, 'pointerdown'), event_with('pointerdown', '', held))
	if down && run_path(mouse_path(target), event_with('mousedown', '', held)) {
		mut to := unsafe { target }
		for to != unsafe { nil } && !to.takes_focus() {
			to = to.parent
		}
		if to != unsafe { nil } {
			focus(to)
		} else if vcsr_focused != unsafe { nil } {
			blur()
		}
	}
	if voidptr(target.top()) != voidptr(page) {
		return
	}
	run_path(event_path(target, 'pointerup'), event_with('pointerup', '', held))
	if down {
		run_path(mouse_path(target), event_with('mouseup', '', held))
	}
	if voidptr(target.top()) == voidptr(page) {
		run_click(target, held)
	}
}

// mouse_path is the nodes that hear of the mouse on `target`: not a control that is
// disabled, nor what is around it.
fn mouse_path(target &Node) []&Node {
	mut path := []&Node{}
	for n in event_path(target, 'click') {
		if n.tag != 'fieldset' && n.is_disabled() {
			break
		}
		path << n
	}
	return path
}

// run_click runs the `click` handlers, then does what the browser does for the innermost
// control `target` is in, unless one of them prevented it or took the control away.
fn run_click(target &Node, held []string) {
	path := mouse_path(target)
	mut n := target.closest(['input', 'button', 'select', 'textarea', 'a', 'summary', 'label'])
	is_box := n != unsafe { nil } && n.is_box()
	was_on := is_box && n.is_on()
	// a box is on (or off) before its handlers run, and goes back if one prevents it
	group := if is_box { n.group().filter(it.is_on()) } else { []&Node{} }
	if is_box && path.len > 0 {
		n.turn(!was_on || n.kind() == 'radio')
	}
	page := target.top()
	if !run_path(path, event_with('click', '', held)) {
		if is_box {
			n.turn(was_on)
			for r in group {
				mut other := unsafe { r }
				other.turn(true)
			}
		}
		return
	}
	// (a link leads where it does also if its click took it off the page)
	if path.len == 0 || n == unsafe { nil } || (voidptr(n.top()) != voidptr(page) && n.tag != 'a')
		|| (n.is_disabled() && !is_box) {
		return
	}
	if is_box && (n.kind() == 'checkbox' || n.is_on() != was_on) {
		n.changed(event_path(n, 'input'))
		fire(n, name: 'change')
	} else if n.does() == 'submit' {
		submit(n.form(), 'formnovalidate' in n.attrs)
	} else if n.does() == 'reset' {
		reset(n.form())
	} else if n.opens() {
		mut details := n.parent
		details.set_flag('open', 'open' !in details.attrs)
		fire(details, name: 'toggle')
	} else if n.tag == 'label' {
		// a click on a label is one on the control it names, or on the first one in it
		mut of := if 'for' in n.attrs { page } else { n }.all(['button', 'input', 'select', 'textarea'])
		if id := n.attrs['for'] {
			of = of.filter(it.attrs['id'] == id)
		}
		of = of.filter(it.kind() != 'hidden')
		if of.len > 0 && !of[0].is_disabled() {
			focus(of[0])
			run_click(of[0], [])
		}
	} else if n.tag == 'a' && held.len == 0 {
		follow_link(n)
	}
}

// follow_link is what the browser does for a link: it stays on the page if the link opens
// somewhere else, or gives a file.
fn follow_link(link &Node) {
	url := link.attrs['href'] or { return }
	target := (link.attrs['target'] or { '' }).to_lower()
	if 'download' in link.attrs || target !in ['', '_self', '_parent', '_top'] {
		return
	}
	if target == '' || url.starts_with('#') {
		router.follow(url)
	} else {
		router.leave(url)
	}
}

// submit is what a form does when the user sends it: nothing while a field it requires
// is empty, which gets the focus.
fn submit(form &Node, unchecked bool) {
	if form == unsafe { nil } {
		return
	}
	missing := form.controls().filter(it.is_missing())
	if missing.len == 0 || unchecked || 'novalidate' in form.attrs {
		fire(form, name: 'submit')
		return
	}
	for f in missing {
		fire(f, name: 'invalid')
	}
	focus(missing[0])
}

// reset puts the fields of a form back to what its markup says. Nothing tells the signals.
fn reset(form &Node) {
	if form == unsafe { nil } || !fire(form, name: 'reset') {
		return
	}
	for f in form.controls() {
		mut parts := f.all(['option'])
		parts << f
		for n in parts {
			mut node := unsafe { n }
			node.field = FormField{
				value: n.field.value
				bind:  n.field.bind
				flag:  n.field.flag
			}
		}
	}
}

fn (n &Node) is_missing() bool {
	if 'required' !in n.attrs || 'readonly' in n.attrs || n.is_disabled() {
		return false
	}
	return match n.kind() {
		'checkbox' { !n.is_on() }
		'radio' { !n.is_on() && !n.group().any(it.is_on()) }
		else { n.holds() == '' }
	}
}

// press_key fires a keyboard event on what has the focus. It returns false if a handler
// prevented what the browser does for it.
fn press_key(event string, key string, held []string) bool {
	// with no focus, it goes to the page
	return vcsr_focused == unsafe { nil } || fire(vcsr_focused, event_with(event, key, held))
}

fn event_with(name string, key string, held []string) vcsr.DomEvent {
	return vcsr.DomEvent{
		name:  name
		key:   key
		ctrl:  'ctrl' in held
		shift: 'shift' in held
		alt:   'alt' in held
		meta:  'meta' in held
	}
}

fn held_key(name string) string {
	return match name {
		'ctrl' { 'Control' }
		'shift' { 'Shift' }
		'alt' { 'Alt' }
		'meta' { 'Meta' }
		else { panic('vcsr: `${name}` is not a key to hold: ctrl, shift, alt or meta is') }
	}
}

// do_key is what the browser does for a key by itself: it types a letter or takes one away,
// Enter ends a line, clicks a button or sends a form, and Tab goes to the next field.
fn do_key(key string, held []string) {
	mut n := vcsr_focused
	if n == unsafe { nil } {
		return
	}
	if held.any(it != 'shift') {
		if n.is_typed_in() && key in ['Backspace', 'Delete', 'x', 'v', 'z', 'y'] {
			panic('vcsr: the mock does not know what `${held.join('+')}+${key}` does to a text: use input')
		}
		vcsr_selected = vcsr_selected || (key == 'a' && held == ['ctrl'] && n.is_typed_in())
		return
	}
	if key == 'Tab' {
		tab('shift' in held)
		return
	}
	if n.is_set_by(key) {
		panic('vcsr: the mock does not know what `${key}` does to a field of type ${n.kind()}: use input')
	}
	writes := n.is_typed_in() && 'readonly' !in n.attrs
	text := if vcsr_selected { '' } else { n.field.text or { n.holds() } }
	if key in ['Backspace', 'Delete'] && writes {
		left := if key == 'Backspace' { text.runes()#[..-1].string() } else { text }
		if left.len < (n.field.text or { n.holds() }).len {
			n.type_text(left)
		}
		return
	}
	if (key.runes().len != 1 && key != 'Enter') || !press_key('keypress', key, held) {
		return
	}
	n = vcsr_focused
	if n == unsafe { nil } {
		return
	}
	if key == 'Enter' && (n.is_button() || n.tag == 'a') && !n.is_box() {
		run_click(n, [])
	} else if key == 'Enter' && n.tag == 'input' {
		finish(mut n)
		send_form_of(n)
	} else if writes && (n.kind() != 'number' || is_number_char(key[0])) && n.has_room(text) {
		n.type_text(text + if key == 'Enter' { '\n' } else { key })
	}
}

// is_set_by reports whether the key changes what the field holds, other than by typing.
fn (n &Node) is_set_by(key string) bool {
	arrow := key.starts_with('Arrow')
	jump := key in ['PageUp', 'PageDown', 'Home', 'End']
	letter := key.runes().len == 1 && key != ' '
	return match n.kind() {
		'number' { key in ['ArrowUp', 'ArrowDown'] }
		'search' { key == 'Escape' }
		'radio' { arrow }
		'range' { arrow || jump }
		'select' { arrow || jump || letter }
		'date', 'month', 'week', 'time', 'datetime-local' {
			arrow || letter || key in ['Backspace', 'Delete']
		}
		else { false }
	}
}

// tab moves the focus to the next field, link or button of the page, or to the one before.
// The text of a field it goes to is selected.
fn tab(back bool) {
	stops := vcsr_focused.top().all([]).filter(it.is_tab_stop()
		|| voidptr(it) == voidptr(vcsr_focused))
	mut at := 0
	for i, n in stops {
		if voidptr(n) == voidptr(vcsr_focused) {
			at = if back { i - 1 } else { i + 1 }
		}
	}
	if at < 0 || at >= stops.len {
		blur()
		return
	}
	focus(stops[at])
	vcsr_selected = stops[at].is_typed_in() && stops[at].tag == 'input'
}

// send_form_of is Enter in a field: it clicks the first button that sends the form. A
// form that has none is sent if the field is one to type in, and the only one.
fn send_form_of(field &Node) {
	form := field.form()
	if form == unsafe { nil } {
		return
	}
	buttons := form.controls().filter(it.does() == 'submit')
	if buttons.len > 0 {
		run_click(buttons[0], [])
	} else if field.sends() && form.controls().filter(it.sends()).len == 1 {
		submit(form, false)
	}
}

// sends reports whether Enter in the field can send a form that has no button for it.
fn (n &Node) sends() bool {
	return n.tag == 'input' && (n.is_typed_in() || n.kind() in moments)
}

// has_room reports whether a field with `text` in it takes one more character.
fn (n &Node) has_room(text string) bool {
	most := n.attrs['maxlength'] or { return true }
	return n.kind() == 'number' || text.runes().len < most.int()
}

// type_text is the user changing what a field holds. The path of the event is set before
// the handlers run: one may take the field off the page, and the event still goes on to
// what the field was in.
fn (mut n Node) type_text(text string) {
	path := event_path(n, 'input')
	vcsr_selected = false
	if n.is_typed_in() {
		if n.field.before == none {
			n.field.before = n.holds()
		}
		most := (n.attrs['maxlength'] or { '0' }).int()
		n.field.text = if most > 0 && n.kind() != 'number' {
			text.runes()#[..most].string()
		} else {
			text
		}
	} else {
		n.put(GivenValue{ text: text })
	}
	n.changed(path)
	if !n.is_typed_in() { // a choice is made at once
		run_path(path, name: 'change')
	}
}

// finish is the user being done with a field: `change`, if what they typed changed it.
fn finish(mut n Node) {
	before := n.field.before or { return }
	n.field.before = none
	if n.holds() != before {
		fire(n, name: 'change')
	}
}

// changed is the `input` event of a field: its two-way writers run, then the handlers
// (codegen registers @bind before the element's own @input handlers, so the writer runs
// first in the browser too).
fn (mut n Node) changed(path []&Node) {
	v := if n.kind() == 'checkbox' { n.is_on().str() } else { n.holds() }
	outer := begin(n, name: 'input')
	if n.on_input != unsafe { nil } {
		n.on_input(v) // closure writer
	}
	for w in n.writers {
		run_input_listener(w.id, w.gen, v)
	}
	vcsr_now = outer
	run_path(path, name: 'input')
}
