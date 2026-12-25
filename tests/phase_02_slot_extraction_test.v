// Phase 02 — Slot extraction: AST → static HTML skeleton + slot table.
//
// Splits a template into (a) a STATIC HTML string with the dynamic content
// emptied out — embedded in the WASM and registered once as a <template> — and
// (b) a SLOT TABLE: an element-child-index `path` from the clone root, the slot
// `kind`, and the driving expression. The heart of the clone-and-patch model.
//
// IMPLEMENTED. Run: v test tests/phase_02_slot_extraction_test.v
// (with the repo on V's module path; see the repo README).
module main

import vcsr.parser
import vcsr.slots { SlotKind }

// `markup` is the contents of a component's `.html` file (vcsr's dialect).
fn compile(markup string) slots.CompiledTemplate {
	tree := parser.parse_template(markup) or { panic(err) }
	return slots.compile(tree) or { panic(err) }
}

// --- text slots -------------------------------------------------------------

fn test_static_skeleton_empties_text_holes() {
	ct := compile('<h1>{{ count }}</h1>')
	assert ct.html == '<h1></h1>'
	assert ct.slots.len == 1
	assert ct.slots[0].kind == SlotKind.text
}

fn test_text_slot_path_points_to_node() {
	ct := compile('<section><h1>{{ count }}</h1></section>')
	assert ct.slots[0].kind == SlotKind.text
	assert ct.slots[0].path == [0] // h1 is element-child 0 of the root <section>
}

fn test_text_slot_deep_path() {
	ct := compile('<div><section><p>{{ x }}</p></section></div>')
	assert ct.html == '<div><section><p></p></section></div>'
	assert ct.slots[0].kind == SlotKind.text
	assert ct.slots[0].path == [0, 0] // div > section(0) > p(0)
}

// --- event / attr / bind slots ---------------------------------------------

fn test_event_slot_records_name_and_path() {
	ct := compile('<section><button @click="inc">+1</button></section>')
	s := ct.slots[0]
	assert s.kind == SlotKind.event
	assert s.name == 'click'
	assert s.path == [0] // the button is element-child 0
}

fn test_multiple_events_same_node() {
	ct := compile('<button @click="a" @mouseenter="b"></button>')
	assert ct.slots.len == 2
	assert ct.slots[0].kind == SlotKind.event && ct.slots[0].name == 'click'
	assert ct.slots[1].kind == SlotKind.event && ct.slots[1].name == 'mouseenter'
	assert ct.slots[0].path == []int{} && ct.slots[1].path == []int{}
}

fn test_attr_slot() {
	ct := compile('<a :href="url">link</a>')
	s := ct.slots[0]
	assert s.kind == SlotKind.attr
	assert s.name == 'href'
	assert s.path == []int{} // the root <a> itself
	assert ct.html == '<a>link</a>' // the bound attr is stripped from the skeleton
}

fn test_bind_slot() {
	ct := compile('<input @bind="draft" />')
	assert ct.slots[0].kind == SlotKind.bind
	assert ct.slots[0].target_expr == 'draft'
}

// a boolean attribute counts by being there, so it is not written as `disabled="false"`;
// for any other a bool is a text
fn test_boolean_attributes_are_flags() {
	ct := compile('<button :DISABLED="busy" :aria-busy="busy" :hidden="off" :draggable="on"></button>')
	assert ct.slots.map(it.kind) == [SlotKind.flag, .attr, .flag, .attr]
	assert ct.slots.map(it.name) == ['disabled', 'aria-busy', 'hidden', 'draggable']
	assert compile('<svg :hidden="off"></svg>').slots[0].kind == SlotKind.attr // it has none
	assert compile('<svg><input :value="n"></svg>').slots[0].kind == SlotKind.attr // no field
	// those of the HTML standard, `hidden`, and `indeterminate`, which is a property
	for name in 'allowfullscreen async autofocus autoplay checked controls default defer disabled
		formnovalidate hidden indeterminate inert ismap itemscope loop multiple muted nomodule
		novalidate open playsinline readonly required reversed selected'.fields() {
		assert compile('<input :${name}="x">').slots[0].kind == SlotKind.flag, name
	}
}

// :value on a field is what it shows; anywhere else it is an attribute
fn test_the_value_of_a_field_is_a_slot_of_its_own() {
	for field in ['<input :value="x">', '<input type="range" :value="x">',
		'<INPUT type="checkbox" :value="x">', '<textarea :value="x"></textarea>',
		'<select :value="x"></select>'] {
		assert compile(field).slots[0].kind == SlotKind.value, field
	}
	for other in ['<option :value="x">a</option>', '<button :value="x">a</button>',
		'<li :value="x">a</li>'] {
		assert compile(other).slots[0].kind == SlotKind.attr, other
	}
}

fn test_event_slot_carries_modifiers_and_keys() {
	s := compile('<input @keydown.ctrl.enter.prevent="save">').slots[0]
	assert s.modifiers == ['ctrl', 'prevent']
	assert s.keys == ['Enter']
}

fn test_static_attrs_are_preserved_dynamic_stripped() {
	ct := compile('<a href="/x" @click="go">y</a>')
	assert ct.html == '<a href="/x">y</a>'
	assert ct.slots.len == 1 && ct.slots[0].kind == SlotKind.event
}

// --- multiple slots, document order ----------------------------------------

fn test_multiple_slots_keep_document_order_and_paths() {
	ct :=
		compile('<section class="counter"><h1>{{ count }}</h1><p>{{ doubled }}</p><button @click="inc">+1</button></section>')
	assert ct.html == '<section class="counter"><h1></h1><p></p><button>+1</button></section>'
	assert ct.slots.len == 3
	assert ct.slots[0].kind == SlotKind.text && ct.slots[0].path == [0]
	assert ct.slots[1].kind == SlotKind.text && ct.slots[1].path == [1]
	assert ct.slots[2].kind == SlotKind.event && ct.slots[2].path == [2]
	assert ct.slots[2].name == 'click'
}

// --- conditional ------------------------------------------------------------

fn test_cond_slot_marks_anchor() {
	ct := compile('<div><span @if="ok">hi</span></div>')
	assert ct.html == '<div><!----></div>'
	assert ct.slots[0].path == []int{}
	assert ct.slots[0].anchor == 0
	assert ct.slots[0].kind == SlotKind.cond
	assert ct.slots[0].cond_expr == 'ok'
	// the conditional content is kept as a sub-template
	assert ct.slots[0].row.html == '<span>hi</span>'
}

// --- keyed list -------------------------------------------------------------

fn test_list_slot_holds_row_subtemplate() {
	ct := compile('<ul><li @for="item in items" :key="item.id">{{ item.text }}</li></ul>')
	s := ct.slots[0]
	assert s.kind == SlotKind.list
	assert s.path == []int{} // the <ul> is the list container (root)
	assert s.key_expr == 'item.id'
	// the row is compiled into its OWN sub-template, cloned per item
	assert s.row.html == '<li></li>'
	assert s.row.slots.len == 1
	assert s.row.slots[0].kind == SlotKind.text
}

fn test_list_row_keeps_inner_event() {
	ct :=
		compile('<ul><li @for="t in todos" :key="t.id"><button @click="remove(t.id)">x</button></li></ul>')
	row := ct.slots[0].row
	assert row.html == '<li><button>x</button></li>'
	assert row.slots[0].kind == SlotKind.event
	assert row.slots[0].path == [0] // button is element-child 0 of the row <li>
}

// --- misc -------------------------------------------------------------------

fn test_skeleton_is_stable_for_caching() {
	// Identical markup must yield byte-identical skeletons so the build can
	// dedupe/hash templates across components.
	a := compile('<h1>{{ x }}</h1>')
	b := compile('<h1>{{ y }}</h1>')
	assert a.html == b.html // same skeleton, different driving expr
}

fn test_fully_static_template_has_no_slots() {
	ct := compile('<footer>© vcsr</footer>')
	assert ct.slots.len == 0
	assert ct.html == '<footer>© vcsr</footer>'
}

fn test_text_mixed_with_interpolations_is_one_text_slot() {
	ct := compile('<p>Hello {{ name }}, you have {{ n }} items!</p>')
	assert ct.html == '<p></p>'
	assert ct.slots.len == 1
	s := ct.slots[0]
	assert s.kind == SlotKind.text && s.path == []int{} && s.anchor == -1
	assert s.parts.map(it.text) == ['Hello ', 'name', ', you have ', 'n', ' items!']
	assert s.parts.map(it.is_expr) == [false, true, false, true, false]
	assert s.text_exprs() == ['name', 'n']
}

fn test_interpolation_beside_elements_gets_an_anchored_text_node() {
	ct := compile('<p>{{ a }} and <b>bold</b> then {{ b }}</p>')
	assert ct.html == '<p><!----> and <b>bold</b> then <!----></p>'
	assert ct.slots.len == 2
	assert ct.slots[0].anchor == 0 && ct.slots[0].text_exprs() == ['a']
	assert ct.slots[1].anchor == 1 && ct.slots[1].text_exprs() == ['b']
}

fn test_anchor_indices_count_every_anchor_in_the_container() {
	ct := compile('<ul>{{ title }}<li @for="x in xs">{{ x }}</li><p @if="on">y</p></ul>')
	assert ct.html == '<ul><!----><!----><!----></ul>'
	assert ct.slots.map(it.anchor) == [0, 1, 2]
	assert ct.slots.map(it.kind) == [SlotKind.text, .list, .cond]
}

fn test_pretty_printed_template_condenses_to_a_compact_skeleton() {
	ct := compile('<main class="counter">\n  <h1>\n    {{ count }}\n  </h1>\n  <p class="muted">double <span>{{ doubled }}</span></p>\n  <button @click="inc">+1</button>\n</main>')
	assert ct.html == '<main class="counter"><h1></h1><p class="muted">double <span></span></p><button>+1</button></main>'
	assert ct.slots.map(it.path) == [[0], [1, 0], [2]]
}

fn test_inline_spaces_between_elements_survive() {
	assert compile('<p><b>a</b> <i>b</i></p>').html == '<p><b>a</b> <i>b</i></p>'
}

fn test_user_comments_never_reach_the_skeleton() {
	assert compile('<div><!-- note --><p>x</p></div>').html == '<div><p>x</p></div>'
}

fn test_attribute_values_are_quoted_safely() {
	assert compile('<a title=\'say "hi"\'>x</a>').html == '<a title="say &quot;hi&quot;">x</a>'
}

fn test_void_and_self_closed_elements_serialize_correctly() {
	// void: no closing tag; self-closed non-void: closed, so later paths don't shift
	ct := compile('<div><input @bind="name"><span/><b>{{ x }}</b></div>')
	assert ct.html == '<div><input><span></span><b></b></div>'
	assert ct.slots[0].kind == SlotKind.bind && ct.slots[0].path == [0]
	assert ct.slots[1].kind == SlotKind.text && ct.slots[1].path == [2]
}

fn test_whitespace_is_kept_inside_pre() {
	assert compile('<div><pre>  a\n   b  </pre></div>').html == '<div><pre>  a\n   b  </pre></div>'
}

fn test_entities_in_text_slot_parts_are_decoded() {
	// textContent doesn't decode entities, so literal parts arrive decoded
	ct := compile('<p>&copy; {{ year }} &mdash; a &amp; b &lt; c &#x2713; &#65; &bogus; &</p>')
	assert ct.slots[0].parts.map(it.text) == ['© ', 'year', ' — a & b < c ✓ A &bogus; &']
	assert parser.decode_entities('no entities') == 'no entities'
}

// --- review of #15: regressions (#18 #21 #27 #31) ----------------------------

fn test_components_leave_a_mount_anchor_not_their_tag() {
	// #18 + docs/COMPONENTS.md: a component tag never reaches the browser's
	// parser (`<Link>` would become a void <link>); it leaves an anchor, where the
	// child's view goes, and its content no slots
	ct := compile('<nav><Link to="/a"><b>{{ x }}</b></Link><i>{{ y }}</i><Input/></nav>')
	assert ct.html == '<nav><!----><i></i><!----></nav>'
	assert ct.slots.map(it.kind) == [.child, .text, .child]
	assert ct.slots.map(it.anchor) == [0, -1, 1]
	assert ct.slots.map(it.child.tag) == ['Link', '', 'Input']
	assert ct.slots[1].path == [0] && ct.slots[1].parts[0].text == 'y'
	// the anchor counts: a later anchored slot in the same container shifts
	ct2 := compile('<p><Badge/>{{ a }}<b>!</b></p>')
	assert ct2.html == '<p><!----><!----><b>!</b></p>'
	assert ct2.slots[1].anchor == 1
}

fn test_a_component_can_be_all_of_a_template() {
	ct := compile('<Card :title="title" />')
	assert ct.is_child() && ct.html == '<!---->'
	assert ct.slots.len == 1 && ct.slots[0].kind == .child
	assert ct.slots[0].child.tag == 'Card' && ct.slots[0].child.props[0].expr == 'title'
	assert !compile('<div><Card /></div>').is_child()
}

// a component can be a part of a picture: the browser reads its markup inside an <svg>
fn test_a_root_that_is_only_found_in_svg_is_parsed_there() {
	ct := compile('<g :fill="color"><circle r="4"/><linearGradient id="x"/></g>')
	assert ct.html == '<g><circle r="4"></circle><linearGradient id="x"></linearGradient></g>'
	assert ct.wrap == 'svg'
	for html in ['<svg><circle r="4"/></svg>', '<a href="/">x</a>', '<title>x</title>', '<Line />'] {
		assert compile(html).wrap == '', html
	}
}

fn test_text_slot_parts_decode_every_html5_reference() {
	// #21: a text slot is set through textContent, so its literal parts are
	// decoded at build time with the browser's full table and rules
	parts := fn (src string) []string {
		return compile('<p>${src}{{ x }}</p>').slots[0].parts.map(it.text)
	}
	assert parts('Don&rsquo;t &ge; &ne; &eacute;t&eacute; &frac12; &pound; &notin; &AMP; ') == [
		'Don’t ≥ ≠ été ½ £ ∉ & ',
		'x',
	]
	assert parts('&copy 2026 &amp &lt3 &notin &ampx ') == ['© 2026 & <3 ¬in &x ', 'x'] // legacy, no `;`
	assert parts('&#65 &#x41 b &#169abc; &#00000000065; ') == ['A A b ©abc; A ', 'x']
	assert parts('&#150;&#x80;&#x9F;&#0;&#x110000;&#xD800;&#4294967361;&#x1_F600;') == [
		'–€Ÿ����\u0001_F600;',
		'x',
	]
	assert parts('&bogus; & &#; &#x; &; ') == ['&bogus; & &#; &#x; &; ', 'x']
}

fn test_pre_keeps_an_authored_leading_newline_through_the_skeleton() {
	// #27: the parser drops the newline after <pre>; one the author wrote
	// after that must survive the browser's own drop, so it is doubled
	assert compile('<div><pre>\n\nkept</pre></div>').html == '<div><pre>\n\nkept</pre></div>'
	assert compile('<div><pre>\nplain</pre></div>').html == '<div><pre>plain</pre></div>'
	assert compile('<div><pre>\n{{ code }}\n</pre></div>').slots[0].parts.map(it.text) == [
		'code',
		'\n',
	]
}

fn test_a_lt_that_is_text_is_escaped_in_the_skeleton() {
	// #31: `<?…` is text to vcsr but a bogus comment to the browser, which
	// would shift the anchors; `<` written as text is escaped
	ct := compile('<div><b>x</b> write <?xml version="1.0"?> 1 < 2, then {{ y }}<i>{{ z }}</i></div>')
	assert ct.html == '<div><b>x</b> write &lt;?xml version="1.0"?> 1 &lt; 2, then <!----><i></i></div>'
	assert ct.slots[0].anchor == 0
}

// --- second review of #15 -------------------------------------------------------

fn expect_compile_error(markup string, want string) {
	tree := parser.parse_template(markup) or { panic(err) }
	slots.compile(tree) or {
		assert err.msg().contains(want), err.msg()
		return
	}
	assert false, 'expected "${markup}" to fail'
}

fn test_root_if_and_for_are_errors_not_dropped() {
	expect_compile_error('<section @if="show"><p>x</p></section>', 'cannot have @if, @else or @for')
	expect_compile_error('<ul @for="x in xs"><li>{{ x }}</li></ul>', 'cannot have @if, @else or @for')
	expect_compile_error('<section @else><p>x</p></section>', 'cannot have @if, @else or @for')
}

fn test_text_bodies_become_one_text_slot() {
	ct := compile('<form><textarea>Dear {{ name }},<br>thanks &amp; bye</textarea></form>')
	assert ct.html == '<form><textarea></textarea></form>'
	assert ct.slots[0].parts.map(it.text) == ['Dear ', 'name', ',<br>thanks & bye']
	st := compile('<div><style>a::after { content: "&amp;" } p { color: {{ c }} }</style></div>')
	assert st.html == '<div><style></style></div>'
	assert st.slots[0].parts.map(it.text) == [
		'a::after { content: "&amp;" } p { color: ',
		'c',
		' }',
	] // raw text: not decoded
	assert compile('<div><script>if (a < b) go()</script></div>').html == '<div><script>if (a < b) go()</script></div>'
}

fn test_bindings_inside_template_are_an_error() {
	expect_compile_error('<div><template><p>{{ x }}</p></template></div>', '<template>')
	assert compile('<div><template><p>static</p></template></div>').slots.len == 0
}

fn test_bind_is_wired_before_the_elements_events() {
	ct := compile('<input @input="typed" @bind="name">')
	assert ct.slots.map(it.kind) == [SlotKind.bind, .event]
}

fn test_bound_attribute_names_fold_like_setattribute() {
	ct := compile('<div :ariaLabel="x"><svg :viewBox="v"></svg></div>')
	assert ct.slots.map(it.name) == ['arialabel', 'viewBox']
}

fn test_an_authored_newline_written_as_a_reference_survives() {
	assert compile('<div><pre>&#10;&#10;x</pre></div>').html == '<div><pre>\n&#10;x</pre></div>'
}

fn test_raw_text_keeps_its_braces() {
	css := '@media (x){@supports (y){.a{.b{color:red}}}}'
	assert compile('<div><style>${css}</style></div>').html == '<div><style>${css}</style></div>'
}

// --- @if / @else-if / @else chains (roadmap 4) -----------------------------------

fn test_a_chain_is_one_cond_slot_with_one_anchor() {
	ct := compile('<div><p @if="a">1</p><p @else-if="b">{{ n }}</p><p @else>3</p><b>after</b></div>')
	assert ct.html == '<div><!----><b>after</b></div>'
	assert ct.slots.len == 1
	s := ct.slots[0]
	assert s.kind == SlotKind.cond && s.anchor == 0 && s.path == []int{}
	assert s.cond_expr == 'a' && s.row.html == '<p>1</p>'
	assert s.elses.map(it.cond_expr) == ['b', '']
	assert s.elses.map(it.row.html) == ['<p></p>', '<p>3</p>']
	// a branch's bindings are slots of ITS row, with paths from the row's root
	assert s.elses[0].row.slots.len == 1 && s.elses[0].row.slots[0].kind == SlotKind.text
	assert s.elses[0].row.slots[0].path == []int{}
}

fn test_the_whitespace_and_comments_between_branches_go_with_the_chain() {
	ct := compile('<p>a <b @if="x">yes</b> <!-- or --> <i @else>no</i> z</p>')
	assert ct.html == '<p>a <!----> z</p>'
	assert ct.slots.len == 1 && ct.slots[0].elses.len == 1
	// with no @else next, the whitespace after an @if stays
	assert compile('<p><b @if="x">yes</b> <i>no</i></p>').html == '<p><!----> <i>no</i></p>'
}

fn test_two_chains_in_one_container_get_their_own_anchors() {
	ct := compile('<div><p @if="a">1</p><p @else>2</p><p @if="b">3</p><b>x</b><p @if="c">4</p><p @else>5</p></div>')
	assert ct.html == '<div><!----><!----><b>x</b><!----></div>'
	assert ct.slots.map(it.anchor) == [0, 1, 2]
	assert ct.slots.map(it.elses.len) == [1, 0, 1]
}

fn test_a_row_can_hold_a_chain_of_its_own() {
	ct := compile('<div><section @if="open"><p @if="a">1</p><p @else>2</p><button @click="go">x</button></section></div>')
	row := ct.slots[0].row
	assert row.html == '<section><!----><button>x</button></section>'
	assert row.slots.map(it.kind) == [SlotKind.cond, .event]
	assert row.slots[0].row.html == '<p>1</p>' && row.slots[0].elses[0].row.html == '<p>2</p>'
}

fn test_rows_carry_the_scope_attribute() {
	tree := parser.parse_template('<div><p @if="a">1</p><p @else><b>2</b></p></div>') or {
		panic(err)
	}
	ct := slots.compile(tree, scope_attr: 'data-s-x') or { panic(err) }
	assert ct.slots[0].row.html == '<p data-s-x>1</p>'
	assert ct.slots[0].elses[0].row.html == '<p data-s-x><b data-s-x>2</b></p>'
}

fn test_a_row_inside_svg_or_math_is_parsed_inside_one() {
	ct := compile('<div><svg><circle @if="a" r="1"></circle><g><rect @if="b"></rect></g><foreignObject><p @if="c">html</p></foreignObject></svg><math><mi @if="d">x</mi></math><svg @if="e"></svg></div>')
	rows := ct.slots.map(it.row)
	assert rows.map(it.html) == ['<circle r="1"></circle>', '<rect></rect>', '<p>html</p>', '<mi>x</mi>',
		'<svg></svg>']
	// <circle>/<rect> are SVG only inside an <svg>; the <p> under <foreignObject>
	// is HTML again; an <svg> starts SVG by itself
	assert rows.map(it.wrap) == ['svg', 'svg', '', 'math', '']
}
