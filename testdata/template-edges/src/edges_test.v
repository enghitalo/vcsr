// The GENERATED edges.gen.v on the native mock: it renders exactly the markup
// Chrome renders (../expected.html, checked there by ../check.mjs), its @if
// chains show the branch that holds and its lists follow their signals.
module main

import os
import vcsr

const expected = (os.read_file(os.join_path(@DIR, '..', 'expected.html')) or { panic(err) }).trim_space()

fn test_native_render_matches_the_browser() {
	mut e := Edges{}
	dom := e.view()
	assert dom.html() == expected
}

fn test_if_and_for_rows_follow_their_signals() {
	mut e := Edges{}
	dom := e.view()
	e.toggle()
	e.add()
	html := dom.html()
	assert html.contains('<section class="if"><!----><button')
	assert html.contains('<ul class="for"><li>a</li><li>b</li><li>c</li><!----></ul>')
	e.first.set('<Grace>')
	assert dom.html().contains('<p class="who">Hello, &lt;Grace&gt; Lovelace!</p>')
	// the chain shows its @else row, the table row is gone, and the SVG rows
	// keep the case of their names
	assert dom.html().contains('<p class="chain">a <u>no &lt;Grace&gt;</u><!----> z</p>')
	assert dom.html().contains('<table class="rows"><tbody><!----></tbody></table>')
	assert dom.html().contains('<linearGradient gradientUnits="userSpaceOnUse"></linearGradient><!----></svg>')
	e.n.set(301)
	assert dom.html().contains('<p class="chain">a <i>big</i><!----> z</p>')
	e.toggle()
	assert dom.html().contains('<p class="chain">a <b>yes</b><!----> z</p>')
	assert dom.html().contains('<tbody><tr><td>301</td></tr><!----></tbody>')
	assert dom.html().contains('<circle cx="5" cy="5" r="3"></circle><!----></svg>')
}

fn test_a_condition_guards_its_row() {
	mut e := Edges{}
	dom := e.view()
	e.first.set('Grace')
	dom.dispatch('.clear', 'click')
	assert dom.html().contains('<p class="guard"><!----></p>')
	e.add()
	assert dom.text('.guard b') == 'c'
}

fn test_a_component_branch_leaves_only_the_anchor() {
	mut e := Edges{}
	dom := e.view()
	assert dom.html().contains('<p class="mixed"><!----></p>')
	e.toggle()
	assert dom.html().contains('<p class="mixed"><b>closed</b><!----></p>')
	e.toggle()
	assert dom.html().contains('<p class="mixed"><!----></p>')
}

fn test_match_and_if_expressions_are_conditions() {
	mut e := Edges{}
	dom := e.view()
	e.toggle()
	assert dom.html().contains('<p class="match"><u>i</u><!----></p>')
	e.n.set(0)
	assert dom.html().contains('<p class="match"><i>m</i><!----></p>')
}

// the third letter takes the input off the page; its event still bubbles
fn test_an_input_event_that_removes_its_row_still_bubbles() {
	mut e := Edges{}
	dom := e.view()
	for v in ['a', 'ab', 'abc'] {
		dom.input('.short input', v)
	}
	assert dom.html().contains('<div class="short"><!----><b>3</b></div>')
}

// the focused button leaves, `focusout` empties the list: the branch that held
// when the change began holds no more, and is not built
fn test_a_branch_that_stopped_holding_is_not_built() {
	mut e := Edges{}
	dom := e.view()
	dom.focus('.swap button')
	dom.dispatch('.swap button', 'click')
	assert e.items.get().len == 0
	assert dom.html().contains('<div class="swap"><!----></div>')
}

// emptying the list removes the focused button, whose focusout handler writes
// another signal the guarded row reads: the row is gone before that is patched
fn test_a_write_made_during_another_one_waits_for_the_conditions() {
	mut e := Edges{}
	dom := e.view()
	dom.focus('.nested button')
	dom.dispatch('.nested button', 'click')
	assert e.count.get() == 1
	assert dom.html().contains('<div class="nested"><div><!----></div><!----></div>')
}

// the button leaves, its focusout empties the list, and the condition around
// the block no longer holds: the block's own @else, jobs[at], is never built
fn test_an_outer_condition_acts_before_the_inner_one_builds() {
	mut e := Edges{}
	dom := e.view()
	dom.focus('.outer button')
	dom.dispatch('.outer button', 'click')
	assert dom.html().contains('<div class="outer"><!----></div>')
	assert e.busy.subscriber_count() == 0
}

fn keep_at_in_range(ctx voidptr) {
	mut e := unsafe { &Edges(ctx) }
	if e.at.get() > 0 && e.at.get() >= e.jobs.get().len {
		e.at.set(0)
	}
}

fn drop_a_job(ctx voidptr) {
	mut e := unsafe { &Edges(ctx) }
	if !e.busy.get() && e.jobs.get().len == 0 {
		e.jobs.set(['z'])
	}
}

// the same, with effects that keep the state consistent: they run before the
// block builds the row that reads it
fn test_state_effects_run_before_a_branch_is_built() {
	mut e := &Edges{}
	dom := e.view()
	vcsr.effect_ctx(keep_at_in_range, voidptr(e))
	vcsr.effect_ctx(drop_a_job, voidptr(e))
	dom.focus('.outer button')
	dom.dispatch('.outer button', 'click')
	assert e.at.get() == 0
	assert dom.html().contains('<section><div><b>z</b><!----></div></section><!----></div>')
}
