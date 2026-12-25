// Phase 14 — the Template/bind engine (vcsr.runtime, slice 3).
//
// A compiled component is a static skeleton + a slot table. instance() clones
// the skeleton; bind_* wires each slot to the reactive layer; a signal write
// re-runs ONLY the slots that read it and patches the live node. These pin that
// loop end to end against the native mock DOM (no browser).
//
//   v -enable-globals test tests/phase_14_runtime_engine_test.v
module main

import vcsr { signal }
import vcsr.runtime { SlotDesc, Template, View, bind_attr_ctx, bind_event_ctx, bind_if_ctx, bind_text_ctx, bind_value_ctx, to_str }

// A text slot shows a string itself: the wasm never frees memory, so a copy would stay.
fn test_to_str_takes_a_string_as_it_is() {
	text := 'ab'.repeat(2)
	assert to_str(text).str == text.str
	assert to_str(7) + to_str(1.5) + to_str(true) == '71.5true'
}

// Card is a component as codegen sees one: signals, and top-level functions that take it as
// a `voidptr`.
@[heap]
struct Card {
mut:
	n    &vcsr.Signal[int]    = unsafe { nil }
	text &vcsr.Signal[string] = unsafe { nil }
	log  []string
}

fn card(n int, text string) &Card {
	return &Card{
		n:    signal(n)
		text: signal(text)
	}
}

fn card_n(ctx voidptr) string {
	c := unsafe { &Card(ctx) }
	return to_str(c.n.get())
}

fn card_double(ctx voidptr) string {
	c := unsafe { &Card(ctx) }
	return to_str(c.n.get() * 2)
}

fn card_more(ctx voidptr) {
	c := unsafe { &Card(ctx) }
	c.n.set(c.n.get() + 1)
}

fn card_gives_text(ctx voidptr, field voidptr) {
	runtime.give_value(field, card_text(ctx))
}

fn card_text(ctx voidptr) string {
	c := unsafe { &Card(ctx) }
	return c.text.get()
}

fn card_set_text(ctx voidptr, v string) {
	c := unsafe { &Card(ctx) }
	c.text.set(v)
}

fn card_logs_the_text(ctx voidptr) {
	mut c := unsafe { &Card(ctx) }
	c.log << 'one:${c.text.peek()}'
}

fn card_logs_two(ctx voidptr) {
	mut c := unsafe { &Card(ctx) }
	c.log << 'two'
}

// The counter: two text slots reading one signal + a click handler that writes it.
// The full clone → bind → patch loop.
fn test_counter_text_and_event_loop() {
	c := card(2, '')
	tpl := Template{
		html:  '<main class="counter"><h1></h1><p class="muted">double <span></span></p><button>+1</button></main>'
		slots: [
			SlotDesc{
				kind: .text
				path: [0]
			}, // h1
			SlotDesc{
				kind: .text
				path: [1, 0]
			}, // span inside p (nested path)
			SlotDesc{
				kind: .event
				path: [2]
				name: 'click'
			}, // button
		]
	}
	mut ins := tpl.instance()
	bind_text_ctx(mut ins, 0, voidptr(c), card_n)
	bind_text_ctx(mut ins, 1, voidptr(c), card_double)
	bind_event_ctx(mut ins, 2, voidptr(c), card_more)
	dom := ins.view()
	assert dom.html().contains('<h1>2</h1>')
	assert dom.html().contains('double <span>4</span>') // nested slot + leading text kept
	assert dom.html().contains('<button>+1</button>') // static text untouched

	dom.click('button') // count is 3, and both texts say so
	assert dom.html().contains('<h1>3</h1>')
	assert dom.html().contains('<span>6</span>')
}

fn test_attr_binding_follows_signal() {
	c := card(0, 'on')
	tpl := Template{
		html:  '<div><span></span></div>'
		slots: [SlotDesc{ kind: .attr, path: [0], name: 'class' }]
	}
	mut ins := tpl.instance()
	bind_attr_ctx(mut ins, 0, 'class', voidptr(c), card_text)
	dom := ins.view()
	assert dom.html().contains('<span class="on">')
	c.text.set('off')
	assert dom.html().contains('<span class="off">')
}

fn test_two_way_value_binding() {
	c := card(0, 'alice')
	tpl := Template{
		html:  '<form><textarea></textarea></form>'
		slots: [SlotDesc{ kind: .bind, path: [0] }]
	}
	mut ins := tpl.instance()
	bind_value_ctx(mut ins, 0, voidptr(c), card_gives_text, card_set_text)
	dom := ins.view()
	assert dom.value_of('textarea') == 'alice'
	c.text.set('carol')
	assert dom.value_of('textarea') == 'carol'
	dom.input('textarea', 'bob')
	assert c.text.get() == 'bob' && dom.value_of('textarea') == 'bob'
}

// Text that follows an element must stay after it (ordered children), and a
// text slot resolves to the right nested element regardless of surrounding text.
fn test_interleaved_text_keeps_source_order() {
	c := card(0, 'Y')
	tpl := Template{
		html:  '<p>before<b></b>after</p>'
		slots: [SlotDesc{ kind: .text, path: [0] }] // the <b>, element-index 0
	}
	mut ins := tpl.instance()
	bind_text_ctx(mut ins, 0, voidptr(c), card_text)
	dom := ins.view()
	assert dom.html() == '<p>before<b>Y</b>after</p>' // not "beforeafter<b>"
}

// Void elements get no closing tag (valid HTML).
fn test_void_elements_have_no_closing_tag() {
	tpl := Template{
		html:  '<form><input/></form>'
		slots: []
	}
	mut ins := tpl.instance()
	dom := ins.view()
	assert dom.html() == '<form><input></form>'
}

// Disposing an instance detaches its slot effects: a later signal write must not
// patch the (now unmounted) tree — the leak the review flagged.
fn test_dispose_detaches_slot_effects() {
	c := card(1, '')
	tpl := Template{
		html:  '<div><span></span></div>'
		slots: [SlotDesc{ kind: .text, path: [0] }]
	}
	mut ins := tpl.instance()
	bind_text_ctx(mut ins, 0, voidptr(c), card_n)
	dom := ins.view()
	assert dom.html().contains('<span>1</span>')
	c.n.set(2)
	assert dom.html().contains('<span>2</span>')
	ins.dispose()
	c.n.set(3) // detached → the unmounted node must not be patched
	assert dom.html().contains('<span>2</span>')
}

// --- the mock parses its skeleton as HTML and serializes like the DOM ---------

// #20: `{{{{` leaves a literal `{{` in the skeleton. That is text to the browser,
// and to the mock, which parses the skeleton as HTML, not as a template.
fn test_literal_braces_in_the_skeleton_are_text() {
	c := card(0, 'X')
	tpl := Template{
		html:  '<div><p>type {{ to open, {{x}} too</p><b></b></div>'
		slots: [SlotDesc{ kind: .text, path: [1] }]
	}
	mut ins := tpl.instance()
	bind_text_ctx(mut ins, 0, voidptr(c), card_text)
	assert ins.view().html() == '<div><p>type {{ to open, {{x}} too</p><b>X</b></div>'
}

// #25: html() serializes like the browser's innerHTML. Entities in the skeleton
// are decoded when it is parsed; text and attribute values are escaped on the
// way out, so markup in a value or in decoded text never becomes a live tag.
fn test_html_escapes_text_and_attributes_like_the_dom() {
	c := card(0, '<b>&"x"</b>')
	tpl := Template{
		html:  '<p title="a &amp; &quot;b&quot;">Tom &amp; Jerry &mdash; 1 &lt; 2<span></span><i></i></p>'
		slots: [SlotDesc{ kind: .text, path: [0] }, SlotDesc{ kind: .attr, path: [1], name: 'title' }]
	}
	mut ins := tpl.instance()
	bind_text_ctx(mut ins, 0, voidptr(c), card_text)
	bind_attr_ctx(mut ins, 1, 'title', voidptr(c), card_text)
	assert ins.view().html() == '<p title="a &amp; &quot;b&quot;">Tom &amp; Jerry — 1 &lt; 2<span>&lt;b&gt;&amp;"x"&lt;/b&gt;</span><i title="&lt;b&gt;&amp;&quot;x&quot;&lt;/b&gt;"></i></p>'
	raw := Template{
		html:  '<div><style>a > b { content: "&amp;" }</style>\u00a0</div>'
		slots: []
	}
	mut rins := raw.instance()
	assert rins.view().html() == '<div><style>a > b { content: "&amp;" }</style>&nbsp;</div>'
}

// #33: the mock keeps the skeleton's whitespace as written, as the browser does
// (no template condensing), e.g. the space a dropped user comment left behind.
fn test_skeleton_whitespace_is_kept_as_written() {
	for html in ['<div><span>a</span><span> <b>b</b></span></div>',
		'<div><b>x</b><span><b>y</b> </span>z</div>', '<p>\n  a  <b>b</b>\n</p>'] {
		tpl := Template{
			html:  html
			slots: []
		}
		mut ins := tpl.instance()
		assert ins.view().html() == html
	}
}

// every handler for an event runs, in order, and what the user types is written by the @bind
// before the @input handlers, as the browser does
fn test_every_handler_runs_and_input_writes_first() {
	c := card(0, 'a')
	tpl := Template{
		html:  '<div><input></div>'
		slots: [SlotDesc{
			kind: .bind
			path: [0]
		}, SlotDesc{
			kind: .event
			path: [0]
			name: 'input'
		}, SlotDesc{
			kind: .event
			path: [0]
			name: 'input'
		}]
	}
	mut ins := tpl.instance()
	bind_value_ctx(mut ins, 0, voidptr(c), card_gives_text, card_set_text)
	bind_event_ctx(mut ins, 1, voidptr(c), card_logs_the_text)
	bind_event_ctx(mut ins, 2, voidptr(c), card_logs_two)
	ins.view().input('input', 'xyz')
	assert c.log == ['one:xyz', 'two']
}

// the mock reads the skeleton like the browser: names folded, raw text kept
fn test_skeleton_names_fold_and_raw_text_round_trips() {
	tpl := Template{
		html:  '<DIV TabIndex="0"><xmp>a &amp; <b></xmp><P>x</P></DIV>'
		slots: []
	}
	mut ins := tpl.instance()
	assert ins.view().html() == '<div tabindex="0"><xmp>a &amp; <b></xmp><p>x</p></div>'
}

struct Theme {
mut:
	on   &vcsr.Signal[bool]
	kind &vcsr.Signal[string]
}

fn theme_on(ctx voidptr) bool {
	t := unsafe { &Theme(ctx) }
	return t.on.get()
}

fn theme_kind(ctx voidptr) string {
	t := unsafe { &Theme(ctx) }
	return t.kind.get()
}

// class:name toggles one class and :class adds the classes it names, both
// through classList: the static class and each other's classes stay
fn test_class_toggle_and_classes_keep_the_static_class() {
	mut t := Theme{
		on:   signal(false)
		kind: signal('big red')
	}
	tpl := Template{
		html:  '<div class="card"></div>'
		slots: [SlotDesc{
			kind: .toggle
			path: []
			name: 'on'
		}, SlotDesc{
			kind: .classes
			path: []
		}]
		css:   '.card{x:1}'
	}
	mut ins := tpl.instance()
	runtime.bind_toggle_ctx(mut ins, 0, voidptr(&t), theme_on)
	runtime.bind_classes_ctx(mut ins, 1, voidptr(&t), theme_kind)
	dom := ins.view()
	assert dom.html() == '<div class="card big red"></div>'
	t.on.set(true)
	t.kind.set('red small')
	assert dom.html() == '<div class="card red on small"></div>'
	t.on.set(false)
	assert dom.html() == '<div class="card red small"></div>'
	// a component's stylesheet is added once, however many instances
	_ := tpl.instance()
	assert runtime.styles().filter(it == '.card{x:1}').len == 1
}

// :class never removes a class the static `class` or a class:x provides, and
// the class list stays de-duplicated, as classList keeps it
fn test_classes_leave_owned_classes_and_dedupe() {
	mut t := Theme{
		on:   signal(false)
		kind: signal('btn x y y')
	}
	tpl := Template{
		html:  '<section class="btn btn"></section>'
		slots: [SlotDesc{
			kind: .toggle
			path: []
			name: 'x'
		}, SlotDesc{
			kind: .classes
			path: []
			name: 'btn x'
		}]
	}
	mut ins := tpl.instance()
	runtime.bind_toggle_ctx(mut ins, 0, voidptr(&t), theme_on)
	runtime.bind_classes_ctx(mut ins, 1, voidptr(&t), theme_kind)
	dom := ins.view()
	assert dom.html() == '<section class="btn x y"></section>'
	t.on.set(true)
	t.kind.set('y')
	assert dom.html() == '<section class="btn x y"></section>'
}

// --- @if: rows that come and go (roadmap 4) -------------------------------------

// Mail is another component. The templates below are what codegen emits for
//
//   <section>
//     <p @if="n == 0" class="empty">none</p>
//     <p @else-if="n == 1" class="one">one <button @click="more">+</button></p>
//     <p @else class="many">{{ n }} <input @bind="note"><b @if="note != ''">{{ note }}</b></p>
//   </section>
@[heap]
struct Mail {
mut:
	n     &vcsr.Signal[int]    = unsafe { nil }
	note  &vcsr.Signal[string] = unsafe { nil }
	built []string // the rows built, in order
}

fn mail(n int) &Mail {
	return &Mail{
		n:    signal(n)
		note: signal('')
	}
}

const mail_tpl = Template{
	html:  '<section><!----></section>'
	slots: [SlotDesc{ kind: .cond, path: [], anchor: 0 }]
}

const mail_empty_tpl = Template{
	html:  '<p class="empty">none</p>'
	slots: []
}

const mail_one_tpl = Template{
	html:  '<p class="one">one <button>+</button></p>'
	slots: [SlotDesc{ kind: .event, path: [0], name: 'click' }]
}

const mail_many_tpl = Template{
	html:  '<p class="many"><!----> <input><!----></p>'
	slots: [SlotDesc{
		kind:   .text
		path:   []
		anchor: 0
	}, SlotDesc{
		kind: .bind
		path: [0]
	}, SlotDesc{
		kind:   .cond
		path:   []
		anchor: 1
	}]
}

const mail_note_tpl = Template{
	html:  '<b></b>'
	slots: [SlotDesc{ kind: .text, path: [] }]
}

fn mail_pick(ctx voidptr) int {
	mut m := unsafe { &Mail(ctx) }
	if m.n.get() == 0 {
		return 0
	}
	if m.n.get() == 1 {
		return 1
	}
	if m.n.get() < 0 {
		return -1 // as a chain with no @else: nothing holds
	}
	return 2
}

fn mail_more(ctx voidptr) {
	mut m := unsafe { &Mail(ctx) }
	m.n.set(m.n.get() + 1)
}

fn mail_n(ctx voidptr) string {
	mut m := unsafe { &Mail(ctx) }
	return to_str(m.n.get())
}

fn mail_note(ctx voidptr) string {
	mut m := unsafe { &Mail(ctx) }
	return m.note.get()
}

fn mail_give_note(ctx voidptr, field voidptr) {
	mut m := unsafe { &Mail(ctx) }
	runtime.give_value(field, m.note.get())
}

fn mail_set_note(ctx voidptr, v string) {
	mut m := unsafe { &Mail(ctx) }
	m.note.set(v)
}

fn mail_has_note(ctx voidptr) int {
	mut m := unsafe { &Mail(ctx) }
	return if m.note.get() != '' { 0 } else { -1 }
}

fn mail_note_view(ctx voidptr, branch int) View {
	mut ins := mail_note_tpl.instance()
	bind_text_ctx(mut ins, 0, ctx, mail_note)
	return ins.view()
}

fn mail_build(ctx voidptr, branch int) View {
	mut m := unsafe { &Mail(ctx) }
	m.built << ['empty', 'one', 'many'][branch]
	match branch {
		0 {
			mut ins := mail_empty_tpl.instance()
			return ins.view()
		}
		1 {
			mut ins := mail_one_tpl.instance()
			bind_event_ctx(mut ins, 0, ctx, mail_more)
			return ins.view()
		}
		else {
			mut ins := mail_many_tpl.instance()
			bind_text_ctx(mut ins, 0, ctx, mail_n)
			bind_value_ctx(mut ins, 1, ctx, mail_give_note, mail_set_note)
			bind_if_ctx(mut ins, 2, ctx, mail_has_note, mail_note_view)
			return ins.view()
		}
	}
}

fn mail_view(m &Mail) View {
	mut ins := mail_tpl.instance()
	bind_if_ctx(mut ins, 0, voidptr(m), mail_pick, mail_build)
	return ins.view()
}

// only the branch that holds is on the page, right before the anchor; the
// anchor comment itself stays empty
fn test_if_renders_the_branch_that_holds() {
	mut m := mail(0)
	dom := mail_view(m)
	assert dom.html() == '<section><p class="empty">none</p><!----></section>'
	m.n.set(1)
	assert dom.html() == '<section><p class="one">one <button>+</button></p><!----></section>'
	m.n.set(7)
	assert dom.html() == '<section><p class="many">7<!----> <input><!----></p><!----></section>'
	m.n.set(-1)
	assert dom.html() == '<section><!----></section>' // no branch holds, no @else
	m.n.set(0)
	assert dom.html() == '<section><p class="empty">none</p><!----></section>'
}

// a row is built when its branch starts to hold, not each time its condition
// is read: a write that keeps the branch leaves the row (and its state) alone
fn test_if_keeps_the_row_while_its_branch_holds() {
	mut m := mail(5)
	dom := mail_view(m)
	dom.input('input', 'typed')
	m.n.set(6)
	m.n.set(7)
	assert m.built == ['many']
	assert dom.text('.many') == '7 typed' // the row re-patched its own text (and shows the note)
	assert dom.value_of('input') == 'typed' // and kept what the user typed
}

// the bindings of a row are live: an event inside it runs its handler, which
// here swaps the row for another branch
fn test_events_and_bindings_inside_a_row_are_live() {
	mut m := mail(1)
	dom := mail_view(m)
	dom.dispatch('.one button', 'click')
	assert m.n.peek() == 2
	assert dom.count('.one') == 0 && dom.count('.many') == 1
	// a nested @if inside the row follows its own condition
	assert dom.count('.many b') == 0
	dom.input('.many input', 'hi')
	assert dom.html() == '<section><p class="many">2<!----> <input><b>hi</b><!----></p><!----></section>'
	dom.input('.many input', '')
	assert dom.count('.many b') == 0
}

// a row that goes away gives back all it took: its effects (the signals it
// read have no subscriber left), its DOM listeners and its node handles, and
// so do the rows inside it
fn test_a_row_that_goes_away_leaves_nothing_behind() {
	mut m := mail(0)
	mut dom := mail_view(m)
	handles := runtime.live_handles()
	listeners := runtime.live_listeners()
	for _ in 0 .. 3 {
		m.n.set(9)
		dom.input('.many input', 'note') // shows the nested row too
		assert runtime.live_handles() > handles
		assert runtime.live_listeners() > listeners
		assert m.note.subscriber_count() == 3 // the input, the nested @if, its text
		m.n.set(0)
		assert runtime.live_handles() == handles
		assert runtime.live_listeners() == listeners
		assert m.note.subscriber_count() == 0
		assert m.n.subscriber_count() == 1 // the @if chain itself
		m.note.set('')
	}
	// disposing the view takes its rows with it
	m.n.set(9)
	dom.input('.many input', 'note')
	dom.dispose()
	assert m.n.subscriber_count() == 0 && m.note.subscriber_count() == 0
	assert runtime.live_listeners() == listeners
	dom.dispose() // a second dispose is a no-op
	assert runtime.live_listeners() == listeners
}

fn one_row(m &Mail) View {
	mut ins := mail_one_tpl.instance()
	bind_event_ctx(mut ins, 0, voidptr(m), mail_more)
	return ins.view()
}

// a listener of a view that went away does not run, though the DOM still calls
// it (the browser runs the listeners of a node that an earlier listener of the
// same event removed) — not even once a new view's listener took over its id
fn test_a_listener_of_a_view_that_went_away_does_not_run() {
	mut m := mail(5)
	mut old := one_row(m)
	old.dispatch('button', 'click')
	assert m.n.peek() == 6 // live: the handler runs
	old.dispose()
	old.dispatch('button', 'click') // what the DOM does to a removed node's listener
	assert m.n.peek() == 6
	listeners := runtime.live_listeners()
	new := one_row(m) // its listener takes the id `old` just gave back
	assert runtime.live_listeners() == listeners + 1
	old.dispatch('button', 'click')
	assert m.n.peek() == 6 // the old node does not run the new view's handler
	new.dispatch('button', 'click')
	assert m.n.peek() == 7
}

// --- a handler that runs while a row leaves the page -----------------------------
//
// Taking a focused node off the page blurs it there and then, so `blur` and
// `focusout` handlers above it run in the middle of the block's work.

fn mail_reset(ctx voidptr) {
	mut m := unsafe { &Mail(ctx) }
	m.n.set(0)
}

// the handler changes the condition the block is acting on: the block picks
// again, so the row it was about to build, whose condition no longer holds, is
// never built. No row is left over.
fn test_a_condition_changed_while_its_row_leaves_is_picked_again() {
	mut m := mail(5)
	tpl := Template{
		html:  '<section><!----></section>'
		slots: [SlotDesc{
			kind: .event
			path: []
			name: 'focusout'
		}, SlotDesc{
			kind:   .cond
			path:   []
			anchor: 0
		}]
	}
	mut ins := tpl.instance()
	bind_event_ctx(mut ins, 0, voidptr(m), mail_reset)
	bind_if_ctx(mut ins, 1, voidptr(m), mail_pick, mail_build)
	dom := ins.view()
	handles := runtime.live_handles()
	dom.focus('.many input')
	m.n.set(1) // the `many` row leaves: its input blurs, the handler sets n = 0
	assert dom.html() == '<section><p class="empty">none</p><!----></section>'
	assert m.built == ['many', 'empty'] // never `one`, whose condition no longer held
	assert runtime.live_handles() == handles - 3 // `many` held 4 nodes, `empty` holds 1
}

@[heap]
struct Nest {
mut:
	outer &vcsr.Signal[bool] = unsafe { nil }
	edit  &vcsr.Signal[bool] = unsafe { nil }
}

const nest_outer_tpl = Template{
	html:  '<div class="outer"><!----></div>'
	slots: [SlotDesc{ kind: .cond, path: [], anchor: 0 }]
}

const nest_edit_tpl = Template{
	html:  '<p class="edit"><input></p>'
	slots: []
}

const nest_show_tpl = Template{
	html:  '<p class="show">saved</p>'
	slots: []
}

fn nest_outer_pick(ctx voidptr) int {
	mut n := unsafe { &Nest(ctx) }
	return if n.outer.get() { 0 } else { -1 }
}

fn nest_edit_pick(ctx voidptr) int {
	mut n := unsafe { &Nest(ctx) }
	return if n.edit.get() { 0 } else { 1 }
}

fn nest_edit_build(ctx voidptr, branch int) View {
	mut ins := if branch == 0 { nest_edit_tpl.instance() } else { nest_show_tpl.instance() }
	return ins.view()
}

fn nest_outer_build(ctx voidptr, branch int) View {
	mut ins := nest_outer_tpl.instance()
	bind_if_ctx(mut ins, 0, ctx, nest_edit_pick, nest_edit_build)
	return ins.view()
}

fn nest_close(ctx voidptr) {
	mut n := unsafe { &Nest(ctx) }
	n.outer.set(false)
}

// the handler disposes the view the block itself is in: the block stops there
// (its anchor is gone), instead of putting its next row before a dead anchor
fn test_a_block_disposed_while_its_row_leaves_stops() {
	mut n := &Nest{
		outer: signal(true)
		edit:  signal(true)
	}
	tpl := Template{
		html:  '<section><!----></section>'
		slots: [SlotDesc{
			kind: .event
			path: []
			name: 'focusout'
		}, SlotDesc{
			kind:   .cond
			path:   []
			anchor: 0
		}]
	}
	base := runtime.live_handles()
	mut ins := tpl.instance()
	bind_event_ctx(mut ins, 0, voidptr(n), nest_close)
	bind_if_ctx(mut ins, 1, voidptr(n), nest_outer_pick, nest_outer_build)
	mut dom := ins.view()
	assert dom.html() == '<section><div class="outer"><p class="edit"><input></p><!----></div><!----></section>'
	dom.focus('.edit input')
	n.edit.set(false) // the edit row leaves → focusout → the outer row is disposed
	assert dom.html() == '<section><!----></section>'
	assert n.edit.subscriber_count() == 0
	dom.dispose()
	assert runtime.live_handles() == base
}

// Form is a row with a field, and the handlers it can leave through:
//
//	<section @focusout="left">
//	  <div @if="open" @focusout="row_left"><p @if="edit"><input></p></div>
//	</section>
@[heap]
struct Form {
mut:
	open     &vcsr.Signal[bool] = unsafe { nil }
	edit     &vcsr.Signal[bool] = unsafe { nil }
	other    &vcsr.Signal[int]  = unsafe { nil }
	view     View
	close    bool // `left` disposes the view
	left     int
	row_left int
}

const form_tpl = Template{
	html:  '<section><!----></section>'
	slots: [SlotDesc{ kind: .event, path: [], name: 'focusout' }, SlotDesc{
		kind:   .cond
		path:   []
		anchor: 0
	}]
}

const form_row_tpl = Template{
	html:  '<div><!----></div>'
	slots: form_tpl.slots
}

fn form_left(ctx voidptr) {
	mut f := unsafe { &Form(ctx) }
	f.left++
	f.other.get()
	if f.close {
		f.view.dispose()
	}
}

fn form_row_left(ctx voidptr) {
	mut f := unsafe { &Form(ctx) }
	f.row_left++
}

fn form_open(ctx voidptr) int {
	mut f := unsafe { &Form(ctx) }
	return if f.open.get() { 0 } else { -1 }
}

fn form_edit(ctx voidptr) int {
	mut f := unsafe { &Form(ctx) }
	return if f.edit.get() { 0 } else { 1 }
}

fn form_row(ctx voidptr, _ int) View {
	mut ins := form_row_tpl.instance()
	bind_event_ctx(mut ins, 0, ctx, form_row_left)
	bind_if_ctx(mut ins, 1, ctx, form_edit, nest_edit_build)
	return ins.view()
}

fn form() &Form {
	mut f := &Form{
		open:  signal(true)
		edit:  signal(true)
		other: signal(0)
	}
	mut ins := form_tpl.instance()
	bind_event_ctx(mut ins, 0, voidptr(f), form_left)
	bind_if_ctx(mut ins, 1, voidptr(f), form_open, form_row)
	f.view = ins.view()
	f.view.focus('input')
	return f
}

// a row that leaves with the focus in it runs the handlers above it, never its own,
// and what those read is no reason for the @if to run again
fn test_a_row_that_leaves_runs_no_handler_of_its_own() {
	mut f := form()
	f.edit.set(false) // the inner row leaves, and the outer one is still there
	assert f.row_left == 1 && f.left == 1
	f = form()
	f.open.set(false) // both leave
	assert f.row_left == 0 && f.left == 1
	assert f.other.subscriber_count() == 0
	assert f.view.html() == '<section><!----></section>'
}

// a handler may dispose the whole view while one of its rows is leaving: the block
// stops there, and nothing is left behind
fn test_a_view_disposed_while_its_row_leaves_stops() {
	base := runtime.live_handles()
	mut f := form()
	f.close = true
	f.edit.set(false)
	assert f.left == 1
	assert f.open.subscriber_count() == 0 && f.edit.subscriber_count() == 0
	assert runtime.live_handles() == base
}

// --- a condition guards its row -----------------------------------------------------

// Guard is <section><p @if="on && items.len > 0">{{ items[0] }}</p></section>
@[heap]
struct Guard {
mut:
	on    &vcsr.Signal[bool]     = unsafe { nil }
	items &vcsr.Signal[[]string] = unsafe { nil }
}

const guard_row_tpl = Template{
	html:  '<p></p>'
	slots: [SlotDesc{ kind: .text, path: [] }]
}

fn guard_pick(ctx voidptr) int {
	mut g := unsafe { &Guard(ctx) }
	return if g.on.get() && g.items.get().len > 0 { 0 } else { -1 }
}

fn guard_first(ctx voidptr) string {
	mut g := unsafe { &Guard(ctx) }
	return g.items.get()[0]
}

fn guard_build(ctx voidptr, branch int) View {
	mut ins := guard_row_tpl.instance()
	bind_text_ctx(mut ins, 0, ctx, guard_first)
	return ins.view()
}

// a row's bindings may rely on the condition above them (`items.len > 0` guards
// `items[0]`), so the @if acts on a write before they do, also after a write to
// its other signal made it subscribe to `items` again, behind its own row
fn test_a_condition_runs_before_the_row_it_guards() {
	mut g := &Guard{
		on:    signal(true)
		items: signal(['a'])
	}
	mut ins := mail_tpl.instance()
	bind_if_ctx(mut ins, 0, voidptr(g), guard_pick, guard_build)
	dom := ins.view()
	assert dom.html() == '<section><p>a</p><!----></section>'
	g.on.set(true)
	g.items.set([]string{})
	assert dom.html() == '<section><!----></section>'
	g.items.set(['b'])
	assert dom.html() == '<section><p>b</p><!----></section>'
}

fn guard_on(ctx voidptr) int {
	mut g := unsafe { &Guard(ctx) }
	return if g.on.get() { 0 } else { -1 }
}

fn guard_count(ctx voidptr) {
	mut g := unsafe { &Guard(ctx) }
	g.on.set(g.items.get().len > 0)
}

// the same when the condition is a signal that another effect keeps: the @if is
// queued by that effect's write, behind the row's bindings, and still runs first
fn test_a_condition_that_an_effect_keeps_runs_before_the_row() {
	mut g := &Guard{
		on:    signal(false)
		items: signal(['a'])
	}
	vcsr.effect_ctx(guard_count, voidptr(g))
	mut ins := mail_tpl.instance()
	bind_if_ctx(mut ins, 0, voidptr(g), guard_on, guard_build)
	dom := ins.view()
	assert dom.html() == '<section><p>a</p><!----></section>'
	g.items.set([]string{})
	assert dom.html() == '<section><!----></section>'
}

// --- a loop through rows ------------------------------------------------------------

// Spin is <p><b @if="n % 2 == 0">{{ consume }}<i>{{ raise }}</i></b><u @else>(same)</u></p>,
// whose methods write while they render
@[heap]
struct Spin {
mut:
	n    &vcsr.Signal[int]  = unsafe { nil }
	flag &vcsr.Signal[bool] = unsafe { nil }
}

const spin_tpl = Template{
	html:  '<p><!----></p>'
	slots: [SlotDesc{ kind: .cond, path: [], anchor: 0 }]
}

const spin_row_tpl = Template{
	html:  '<b><s></s><i></i></b>'
	slots: [SlotDesc{ kind: .text, path: [0] }, SlotDesc{ kind: .text, path: [1] }]
}

fn spin_pick(ctx voidptr) int {
	mut s := unsafe { &Spin(ctx) }
	return s.n.get() % 2
}

fn spin_consume(ctx voidptr) string {
	mut s := unsafe { &Spin(ctx) }
	if s.flag.get() {
		s.flag.set(false)
		s.n.set(s.n.peek() + 1)
	}
	return 'c'
}

fn spin_raise(ctx voidptr) string {
	mut s := unsafe { &Spin(ctx) }
	s.flag.set(true)
	return 'r'
}

fn spin_build(ctx voidptr, _ int) View {
	mut ins := spin_row_tpl.instance()
	bind_text_ctx(mut ins, 0, ctx, spin_consume)
	bind_text_ctx(mut ins, 1, ctx, spin_raise)
	return ins.view()
}

// each turn builds the row again, so the effect that closes the loop is a new one
// every time: the flush stops all the same, and later writes work
fn test_a_loop_that_rebuilds_its_row_is_stopped() {
	mut s := &Spin{
		n:    signal(0)
		flag: signal(false)
	}
	base := runtime.live_handles()
	mut ins := spin_tpl.instance()
	bind_if_ctx(mut ins, 0, voidptr(s), spin_pick, spin_build)
	mut dom := ins.view()
	assert s.n.peek() > 1000
	assert dom.html() == '<p><b><s>c</s><i>r</i></b><!----></p>'
	dom.dispose()
	assert runtime.live_handles() == base
	assert s.n.subscriber_count() == 0 && s.flag.subscriber_count() == 0
}
