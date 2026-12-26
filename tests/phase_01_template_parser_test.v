// Phase 01 — Template parser: a `.html` template file → AST.
//
// vcsr parses a component's separate `.html` file (NOT an inline string, NOT a
// V compiler builtin) into a typed AST. Identifiers resolve in the component's
// scope, so the dialect is: `{{ expr }}` interpolation, `@event="handler"`,
// `@bind="signal"`, `class:name`, and the `@if`/`@for` directives.
//
// IMPLEMENTED. Run from the repo with the module on the path, e.g.:
//   ln -s "$PWD" ~/.vmodules/vcsr && v test tests/phase_01_template_parser_test.v
// See ../docs/ARCHITECTURE.md for why templates live in their own files.
module main

import vcsr.parser
import vcsr.ast { NodeKind }
import os

// `parse_template` takes the CONTENTS of a `.html` file.
fn parse(html string) ast.Tree {
	return parser.parse_template(html) or { panic(err) }
}

// --- elements & text --------------------------------------------------------

fn test_parses_single_element() {
	tree := parse('<div></div>')
	assert tree.root.kind == NodeKind.element
	assert tree.root.tag == 'div'
	assert tree.root.children.len == 0
}

fn test_parses_static_text() {
	tree := parse('<p>hello</p>')
	assert tree.root.children[0].kind == NodeKind.text
	assert tree.root.children[0].text == 'hello'
}

fn test_parses_nested_tree() {
	html := '<section class="counter"><h1>{{ count }}</h1><button @click="inc">+1</button></section>'
	tree := parse(html)
	assert tree.root.tag == 'section'
	assert tree.root.children.len == 2
	assert tree.root.children[0].tag == 'h1'
	assert tree.root.children[1].tag == 'button'
}

fn test_parses_deeply_nested_tree() {
	tree := parse('<a><b><c></c></b></a>')
	assert tree.root.tag == 'a'
	assert tree.root.children[0].tag == 'b'
	assert tree.root.children[0].children[0].tag == 'c'
}

fn test_self_closing_tag() {
	tree := parse('<br/>')
	assert tree.root.tag == 'br'
	assert tree.root.self_closing
	assert tree.root.children.len == 0
}

fn test_self_closing_tag_with_space() {
	tree := parse('<input @bind="draft" />')
	assert tree.root.tag == 'input'
	assert tree.root.self_closing
}

fn test_skips_leading_comment() {
	tree := parse('<!-- a header comment -->\n<div></div>')
	assert tree.root.tag == 'div'
}

fn test_child_comment_is_kept_as_a_comment_node() {
	// kept in the AST (so skeleton anchors survive a re-parse); slots drops it
	tree := parse('<div><!-- note --><span>x</span></div>')
	assert tree.root.children.len == 2
	assert tree.root.children[0].kind == .comment
	assert tree.root.children[1].tag == 'span'
}

// --- interpolation ----------------------------------------------------------

fn test_parses_interpolation() {
	tree := parse('<h1>{{ count }}</h1>')
	node := tree.root.children[0]
	assert node.kind == NodeKind.interpolation
	assert node.expr == 'count'
}

fn test_interpolation_allows_expressions() {
	tree := parse('<p>{{ a + b * 2 }}</p>')
	assert tree.root.children[0].expr == 'a + b * 2'
}

fn test_mixed_text_and_interpolation_order() {
	tree := parse('<p>double: {{ x }}!</p>')
	c := tree.root.children
	assert c.len == 3
	assert c[0].kind == NodeKind.text && c[0].text == 'double: '
	assert c[1].kind == NodeKind.interpolation && c[1].expr == 'x'
	assert c[2].kind == NodeKind.text && c[2].text == '!'
}

fn test_adjacent_interpolations() {
	tree := parse('<p>{{ a }}{{ b }}</p>')
	c := tree.root.children
	assert c.len == 2
	assert c[0].expr == 'a' && c[1].expr == 'b'
}

fn test_literal_braces_are_escaped() {
	tree := parse('<code>{{{{ not interpolation }}}}</code>')
	assert tree.root.children[0].kind == NodeKind.text
	assert tree.root.children[0].text.contains('{{')
}

fn test_preserves_utf8_text() {
	tree := parse('<p>Nothing here yet 🎉</p>')
	assert tree.root.children[0].text == 'Nothing here yet 🎉'
}

// --- attributes -------------------------------------------------------------

fn test_parses_static_attributes() {
	tree := parse('<section class="counter" id="c"></section>')
	assert tree.root.attr('class') or { panic(err) } == 'counter'
	assert tree.root.attr('id') or { panic(err) } == 'c'
}

fn test_attribute_value_may_contain_spaces() {
	tree := parse('<div data-x="a b c"></div>')
	assert tree.root.attr('data-x') or { panic(err) } == 'a b c'
}

fn test_single_quoted_attributes() {
	tree := parse("<div class='x'></div>")
	assert tree.root.attr('class') or { panic(err) } == 'x'
}

fn test_missing_attribute_errors() {
	tree := parse('<div></div>')
	tree.root.attr('nope') or {
		assert err.msg().contains('nope')
		return
	}
	assert false, 'expected an error for a missing attribute'
}

// --- events & directives ----------------------------------------------------

fn test_parses_event_handler() {
	tree := parse('<button @click="inc">+1</button>')
	ev := tree.root.events[0]
	assert ev.name == 'click'
	assert ev.handler_expr == 'inc'
}

fn test_parses_multiple_events() {
	tree := parse('<button @click="a" @mouseenter="b"></button>')
	assert tree.root.events.len == 2
	assert tree.root.events[0].name == 'click'
	assert tree.root.events[1].name == 'mouseenter'
}

fn test_event_handler_can_be_an_expression() {
	tree := parse('<button @click="remove(item.id)">x</button>')
	assert tree.root.events[0].handler_expr == 'remove(item.id)'
}

fn test_parses_event_modifiers() {
	tree := parse('<form @submit.prevent="save"></form>')
	ev := tree.root.events[0]
	assert ev.name == 'submit'
	assert ev.modifiers == ['prevent']
	assert ev.keys == []
	assert parse('<b @click.ctrl.shift.once="x">b</b>').root.events[0].modifiers == [
		'ctrl',
		'shift',
		'once',
	]
	for event in ['keydown', 'keyup', 'keypress', 'click', 'dblclick', 'auxclick', 'contextmenu',
		'wheel', 'drop', 'mousedown', 'pointerdown', 'touchstart', 'dragstart'] {
		assert parse('<b @${event}.meta="x">b</b>').root.events[0].modifiers == ['meta'], event
	}
}

// a key event also names keys, by what KeyboardEvent.key calls them
fn test_parses_the_keys_of_an_event() {
	ev := parse('<input @keydown.ctrl.enter.prevent.a.7.f12.esc.space.page-down="save">').root.events[0]
	assert ev.name == 'keydown'
	assert ev.modifiers == ['ctrl', 'prevent']
	assert ev.keys == ['Enter', 'a', '7', 'F12', 'Escape', ' ', 'PageDown']
	assert parse('<input @keyup.X="save">').root.events[0].keys == ['x'] // with shift or not
	names := {
		'enter':     'Enter'
		'tab':       'Tab'
		'esc':       'Escape'
		'escape':    'Escape'
		'space':     ' '
		'up':        'ArrowUp'
		'down':      'ArrowDown'
		'left':      'ArrowLeft'
		'right':     'ArrowRight'
		'backspace': 'Backspace'
		'delete':    'Delete'
		'insert':    'Insert'
		'home':      'Home'
		'end':       'End'
		'page-up':   'PageUp'
		'page-down': 'PageDown'
		'f1':        'F1'
		'f9':        'F9'
	}
	for name, key in names {
		assert parse('<input @keydown.${name}="save">').root.events[0].keys == [key], name
	}
}

fn test_a_modifier_vcsr_does_not_know_is_an_error() {
	expect_error('<div>\n  <input @keydown.entr="save"></div>', 'unknown modifier .entr', '@keydown.entr',
		'line 2, col 10', 'keys such as .enter')
	expect_error('<b @click.enter="x">b</b>', 'unknown modifier .enter', '@click takes', '.ctrl')
	expect_error('<input @input.ctrl="x">', 'unknown modifier .ctrl') // it says nothing of keys
	for key in ['f0', 'f01', 'f+1', 'f13', 'F1'] {
		expect_error('<input @keydown.${key}="x">', 'unknown modifier .${key}')
	}
	expect_error('<input @keydown.?="x">', 'unknown modifier .?')
	expect_error('<input @keydown.="x">', 'unknown modifier')
	expect_error('<input @bind.lazy="x">', '@bind takes no modifiers')
}

// `.prevent` and `.stop` are worth something without a handler, the others are not
fn test_an_event_may_only_prevent_or_stop() {
	assert parse('<form @submit.prevent></form>').root.events[0].handler_expr == ''
	assert parse('<b @click.stop>b</b>').root.events[0].modifiers == ['stop']
	expect_error('<b @click.once>b</b>', '@click.once', 'handler')
	expect_error('<b @="save">b</b>', '@="save"', 'which event', '@click="save"')
}

fn test_a_misspelt_else_if_is_not_an_event() {
	for name in ['elseif', 'elif', 'else_if'] {
		expect_error('<p><b @if="a">x</b><b @${name}="b">y</b></p>', '@${name}', '@else-if')
	}
}

// what a signal cannot hold, or an element without a value, is refused here: it would
// only fail in the browser
fn test_bind_goes_on_a_field_a_signal_can_follow() {
	for field in ['<input @bind="x">', '<input type="range" @bind="x">',
		'<textarea @bind="x"></textarea>', '<select @bind="x"></select>',
		'<color-picker @bind="x"></color-picker>'] {
		assert parse(field).root.binding != none, field
	}
	expect_error('<p>\n <b @bind="x">b</b></p>', '@bind on <b>', 'line 2, col 2', 'form field')
	expect_error('<input TYPE="FILE" @bind="x">', 'choose a file')
	for button in ['submit', 'button', 'reset', 'IMAGE'] {
		expect_error('<input type="${button}" @bind="x">', 'a button has no value')
	}
	for list in ['multiple', 'MULTIPLE', ':multiple="many"'] {
		expect_error('<select ${list} @bind="x"></select>', 'several values')
	}
	expect_error('<p>\n <input @bind="x" @bind="y"></p>', '<input> at line 2, col 2 has two @bind')
}

fn test_only_the_user_chooses_a_file() {
	expect_error('<p><input type="File" :Value="x"></p>', ':Value on <input> at line 1, col 4', 'choose a file')
	assert parse('<input type="file" :accept="x">').root.attr_bindings.len == 1
}

fn test_parses_two_way_bind() {
	tree := parse('<input @bind="draft" />')
	b := tree.root.binding or { panic('expected a @bind') }
	assert b.target_expr == 'draft'
}

fn test_parses_if_directive() {
	tree := parse('<button @if="count > 0">reset</button>')
	cond := tree.root.cond or { panic('expected an @if') }
	assert cond.expr == 'count > 0'
}

fn test_parses_for_directive_with_key() {
	tree := parse('<li @for="item in items" :key="item.id">{{ item.text }}</li>')
	each := tree.root.each or { panic('expected an @for') }
	assert each.item_name == 'item'
	assert each.index_name == ''
	assert each.source_expr == 'items'
	assert each.key_expr == 'item.id'
}

// the index comes first, as in V's own `for`
fn test_for_with_the_index() {
	for src in ['(i, item) in open(items)', ' ( i,item )  in\topen(items) '] {
		tree := parse('<li @for="${src}" :key="i">{{ i }}</li>')
		each := tree.root.each or { panic('expected an @for') }
		assert each.index_name == 'i' && each.item_name == 'item'
		assert each.source_expr == 'open(items)' && each.key_expr == 'i'
	}
}

fn test_for_without_key() {
	tree := parse('<li @for="x in xs">{{ x }}</li>')
	each := tree.root.each or { panic('expected an @for') }
	assert each.item_name == 'x'
	assert each.source_expr == 'xs'
	assert each.key_expr == ''
}

fn test_malformed_for_errors() {
	parser.parse_template('<li @for="garbage">x</li>') or {
		assert err.msg().contains('@for')
		return
	}
	assert false, 'expected a malformed @for error'
}

fn test_parses_dynamic_class() {
	tree := parse('<li class:done="item.done">x</li>')
	cb := tree.root.class_bindings[0]
	assert cb.name == 'done'
	assert cb.expr == 'item.done'
}

// --- child components -------------------------------------------------------

fn test_parses_child_component_with_props() {
	tree := parse('<Button :label="name" kind="ghost" @click="inc" />')
	c := tree.root
	assert c.kind == NodeKind.component
	assert c.tag == 'Button'
	lbl := c.prop('label') or { panic('expected label') }
	assert lbl.bound && lbl.expr == 'name'
	knd := c.prop('kind') or { panic('expected kind') }
	assert !knd.bound && knd.value == 'ghost'
	assert c.events[0].name == 'click' && c.events[0].handler_expr == 'inc'
}

fn test_component_inside_element() {
	tree := parse('<main><Button label="+1" @click="inc" /></main>')
	assert tree.root.tag == 'main'
	child := tree.root.children[0]
	assert child.kind == NodeKind.component
	assert child.tag == 'Button'
}

// --- errors -----------------------------------------------------------------

fn test_rejects_unclosed_tag() {
	parser.parse_template('<div>') or {
		assert err.msg().contains('unclosed')
		return
	}
	assert false, 'expected an error for an unclosed tag'
}

fn test_rejects_mismatched_close() {
	parser.parse_template('<div></span>') or {
		assert err.msg().contains('mismatched')
		return
	}
	assert false, 'expected an error for a mismatched closing tag'
}

fn test_rejects_empty_template() {
	parser.parse_template('   ') or {
		assert err.msg().contains('empty')
		return
	}
	assert false, 'expected an error for an empty template'
}

// --- HTML rules: text vs markup, void elements, whitespace, errors ----------

fn test_lt_inside_interpolation_and_bare_lt_are_text() {
	tree := parse('<p>{{ count < 10 }} and 1 < 2</p>')
	assert tree.root.children.len == 2
	assert tree.root.children[0].expr == 'count < 10'
	assert tree.root.children[1].text == ' and 1 < 2'
}

fn test_void_elements_need_no_closing_tag() {
	tree := parse('<form><input @bind="name"><br><img src="a.png"></form>')
	assert tree.root.children.map(it.tag) == ['input', 'br', 'img']
	assert tree.root.children[0].binding or { panic('no @bind') }.target_expr == 'name'
}

fn test_pretty_printing_whitespace_is_condensed_away() {
	tree := parse('<p>\n    {{ x }}\n</p>')
	assert tree.root.children.len == 1
	assert tree.root.children[0].kind == .interpolation
}

fn test_text_whitespace_runs_collapse_to_one_space() {
	tree := parse('<p>Hello\n      {{ name }}  !</p>')
	assert tree.root.children[0].text == 'Hello '
	assert tree.root.children[2].text == ' !'
}

fn test_unquoted_attribute_value_may_contain_slashes() {
	tree := parse('<a href=/docs/intro>x</a>')
	assert tree.root.attr('href') or { '' } == '/docs/intro'
}

fn test_for_accepts_any_whitespace_around_in() {
	tree := parse('<ul><li @for="item\tin  items">x</li></ul>')
	e := tree.root.children[0].each or { panic('no @for') }
	assert e.item_name == 'item' && e.source_expr == 'items'
}

fn expect_error(src string, wants ...string) {
	parser.parse_template(src) or {
		for w in wants {
			assert err.msg().contains(w), 'error "${err.msg()}" should mention "${w}"'
		}
		return
	}
	assert false, 'expected "${src}" to fail'
}

fn test_errors_report_line_and_column() {
	expect_error('<div>\n  <p></span>\n</div>', 'mismatched', 'line 2, col 6')
}

fn test_what_a_browser_would_move_is_an_error() {
	expect_error('<div>\n  <p>a <div>b</div></p></div>', '<div> at line 2, col 8 cannot be in the <p> at line 2, col 3: a browser ends that one first')
	expect_error('<table><tr><td>1</td></tr></table>', '<tr> at line 1, col 8 has to be right inside a <tbody> or a <thead> or a <tfoot>')
	expect_error('<table>\n <p>1</p></table>', '<p> at line 2, col 2 cannot be right inside the <table> at line 1, col 1: a browser puts it before the table')
	expect_error('<tr>one <td>1</td></tr>', 'text cannot be right inside the <tr> at line 1, col 1')
	expect_error('<table><tbody><tr>one</tr></tbody></table>', 'text cannot be right inside the <tr> at line 1, col 15')
	expect_error('<div><td>1</td></div>', '<td> at line 1, col 6 has to be right inside a <tr>')
	expect_error('<svg><g>\n<p>a</p></g></svg>', '<p> at line 2, col 1 is not an element of <svg>')
	expect_error('<math><mrow><svg><mi><p></p></mi><b></b></svg></mrow></math>', '<b> at line 1, col 34 is not an element of <svg>')
	expect_error('<g><FONT Color="red">a</FONT></g>', '<FONT> at line 1, col 4 is not an element of <svg>')
	expect_error('<body><p>a</p></body>', '<body> at line 1, col 1 is of the page')
	expect_error('<p><image src="a.png"></image></p>', 'is an <img> for a browser')
	expect_error('<A href="/a"><b><a href="/b">b</a></b></A>', '<a> at line 1, col 17 cannot be in the <a> at line 1, col 1')
	expect_error('<template><tr>one</tr></template>', 'text cannot be right inside the <tr>')
	for fine in [
		'<table><tbody><tr><td><p>a</p></td></tr></tbody></table>',
		'<table>\n  <!-- rows -->\n  <tbody>\n    <tr>\n      <td>1</td>\n    </tr>\n  </tbody>\n</table>',
		'<table><input type="Hidden"><script></script><template><tr></tr></template><tbody></tbody></table>',
		'<table><colgroup><col><template></template></colgroup><tbody>{{ rows }}</tbody></table>',
		// what is under a condition or a loop, or another component, is put there afterwards
		'<p><div @if="a">b</div><div @else-if="c">d</div><div @else>e</div></p>',
		'<table><tr @for="row in rows"><td>1</td></tr></table>',
		'<table><Row @for="row in rows" /><Foot /></table>',
		'<a href="/a"><button @if="a"><a href="/b"></a></button></a>',
		'<tr><td>1</td></tr>',
		'<g><font class="a">b</font><desc><p>c</p></desc></g>',
		'<template><form><form></form></form></template>',
	] {
		parse(fine)
	}
}

// nesting.txt has the elements, and then for each way down to one (`li div` is a <div> in an
// <li>) those that Chrome does not leave there: testdata/template-edges/check.mjs asks it.
fn test_what_is_refused_is_what_chrome_moves() {
	lines := os.read_lines(os.join_path(@DIR, '..', 'testdata', 'template-edges', 'nesting.txt'))!
	elements := lines[0].split(' ')
	mut ways := 0
	for i := 1; i + 1 < lines.len; i += 2 {
		for way in lines[i].split(', ') {
			path := way.split(' ')
			before := path.map('<${it}>').join('')
			after := path.reverse().map('</${it}>').join('')
			mut refused := []string{}
			for tag in elements {
				end := if parser.is_void(tag) { '' } else { '</${tag}>' }
				parser.parse_template('${before}<${tag}>${end}${after}') or { refused << tag }
			}
			assert refused.join(' ') == lines[i + 1].trim_space(), way
			ways++
		}
	}
	assert ways > 150 && elements.len > 110
}

fn test_content_after_the_root_is_an_error() {
	expect_error('<div></div><p>lost</p>', 'after the root')
}

fn test_unterminated_interpolation_is_an_error() {
	expect_error('<p>{{ x </p>', 'unterminated {{')
}

fn test_handler_and_directive_values_are_required() {
	expect_error('<button @click>x</button>', '@click', 'handler')
	expect_error('<p @if="">x</p>', '@if')
	expect_error('<p class:="on">x</p>', 'class:')
	expect_error('<li @for="x in xs" :key="">x</li>', ':key')
}

fn test_a_key_goes_with_a_for_and_a_for_is_alone() {
	expect_error('<ul>\n<li :key="x.id">x</li></ul>', ':key', '<li>', 'line 2, col 5', 'needs a @for')
	expect_error('<ul><Row :key="x.id"/></ul>', ':key', '<Row>', 'needs a @for')
	expect_error('<ul><li @for="x in xs" @for="y in ys">x</li></ul>', 'two @for')
}

// --- review of #15: regressions (#18 #19 #26 #27) ----------------------------

fn test_components_named_like_html_tags_are_still_components() {
	// #18: void, raw-text and <pre> rules are HTML's; a PascalCase tag is a
	// component whatever its name, so it has children and a closing tag
	for name in ['Link', 'Input', 'Img', 'Meta', 'Source', 'Br', 'Wbr'] {
		tree := parse('<nav><${name} to="/">Home <b>{{ x }}</b></${name}></nav>')
		c := tree.root.children[0]
		assert c.kind == .component && c.tag == name
		assert c.children.len == 2 && c.children[1].tag == 'b'
	}
	style := parse('<div><Style :theme="t"><b>{{ x }}</b></Style></div>').root.children[0]
	assert style.children.len == 1 && style.children[0].tag == 'b'
	assert style.children[0].children[0].kind == .interpolation
	pre := parse('<div><Pre>\n   <b>{{ x }}</b>\n</Pre></div>').root.children[0]
	assert pre.children.len == 1 && pre.children[0].tag == 'b' // condensed like any element
	assert !parser.is_void('Link') && !parser.is_void('Input')
	assert parser.is_void('input') && parser.is_void('br')
}

fn test_abrupt_empty_comments_are_empty_comments() {
	// #19: `<!-->` and `<!--->` are empty comments (HTML), not a crash
	for src in ['<div><!-->x</div>', '<div><!--->x</div>', '<div><!---->x</div>'] {
		tree := parse(src)
		assert tree.root.children.len == 2, src
		assert tree.root.children[0].kind == .comment && tree.root.children[0].text == ''
		assert tree.root.children[1].text == 'x'
	}
	assert parse('<!--><div><!---->y</div>').root.tag == 'div'
	assert parse('<div><!-- a -- b -->z</div>').root.children[0].text == ' a -- b '
}

fn test_for_source_expression_is_kept_as_written() {
	// #26: only the split around `in` is whitespace-tolerant, not the source
	e := parse('<ul><li @for="w in line.split(\'  \')">{{ w }}</li></ul>').root.children[0].each or {
		panic('no @for')
	}
	assert e.item_name == 'w' && e.source_expr == "line.split('  ')"
	t := parse('<ul><li @for="w\tin\t[\'a  b\',\t\'c\']">x</li></ul>').root.children[0].each or {
		panic('no @for')
	}
	assert t.item_name == 'w' && t.source_expr == "['a  b',\t'c']"
	for bad in ['w in', 'in xs', 'w xs', '1w in xs', 'w inxs', 'i, w in xs', '(w) in xs',
		'(i, w, x) in xs', '(i w) in xs', '(i, 1w) in xs', '(i, ) in xs', '(i, w in xs', '(i, w)inxs',
		'(i, w) of xs', '(i, w) in'] {
		expect_error('<li @for="${bad}">x</li>', '@for')
	}
}

fn test_pre_textarea_listing_drop_one_leading_newline() {
	// #27: the HTML parser ignores a newline right after these start tags
	assert parse('<pre>\nstatic</pre>').root.children[0].text == 'static'
	assert parse('<pre>\n\nkept</pre>').root.children[0].text == '\nkept' // only one
	assert parse('<listing>\nl</listing>').root.children[0].text == 'l'
	c := parse('<pre>\n{{ code }}</pre>').root.children
	assert c.len == 1 && c[0].kind == .interpolation
	t := parse('<div><textarea>\n{{ v }}</textarea></div>').root.children[0].children
	assert t.len == 1 && t[0].kind == .interpolation
	assert parse('<pre> \nx</pre>').root.children[0].text == ' \nx' // not a leading newline
}

fn test_newlines_are_normalized_to_lf() {
	// #27: CRLF and lone CR become LF, as in the HTML input stream
	c := parse('<pre>l1\r\n{{ code }}\r\nl3\rl4</pre>').root.children
	assert c.len == 3 && c[0].text == 'l1\n' && c[2].text == '\nl3\nl4'
	expect_error('<div>\r\n  <p></span>\r\n</div>', 'line 2, col 6')
}

// --- parse_html: a compiled skeleton, read the way the browser reads it -------

fn test_parse_html_reads_a_skeleton_like_the_browser() {
	t := parser.parse_html('<p title="a &amp; b &copy=x">{{ x }} &copy 2026 &lt;b&gt;<!--@if true--><b> </b></p>') or {
		panic(err)
	}
	assert t.root.attrs[0].value == 'a & b &copy=x' // attribute rules: `&copy=` stays
	assert t.root.children.map(it.kind) == [NodeKind.text, .comment, .element]
	assert t.root.children[0].text == '{{ x }} © 2026 <b>' // no interpolation; decoded
	assert t.root.children[1].text == '@if true'
	assert t.root.children[2].children[0].text == ' ' // whitespace as written
	ta := parser.parse_html('<div><textarea>\n<b>&amp;</b></textarea></div>') or { panic(err) }
	assert ta.root.children[0].children[0].text == '<b>&</b>' // RCDATA: no tags
}

// --- second review of #15 -------------------------------------------------------

fn test_html_written_in_capitals_is_html_not_a_component() {
	r := parse('<div><P>Total: <B>{{ n }}</B></p><BR><Card/></div>').root
	assert r.children.map(it.kind) == [NodeKind.element, .element, .component]
	assert r.children[0].children[1].tag == 'B' && parser.is_void('BR')
}

fn test_raw_text_and_rcdata_bodies_are_text_with_interpolations() {
	ta := parse('<div><textarea>Dear {{ name }},<br>thanks</textarea></div>').root.children[0]
	assert ta.children.map(it.kind) == [NodeKind.text, .interpolation, .text]
	assert ta.children[2].text == ',<br>thanks' && !ta.raw_text
	st := parse('<div><style>p { color: {{ c }} } a > b {}</style></div>').root.children[0]
	assert st.raw_text && st.children.map(it.kind) == [NodeKind.text, .interpolation, .text]
	// inside svg/math they are ordinary elements (foreign content)
	svg := parse('<div><svg><title><b>x</b></title><style>g > r {}</style></svg></div>').root.children[0]
	assert svg.foreign && svg.children[0].children[0].tag == 'b' && !svg.children[1].raw_text
	expect_error('<div><plaintext>x</div>', 'plaintext')
}

fn test_leading_newline_written_as_a_reference_is_dropped_too() {
	assert parse('<pre>&#10;x</pre>').root.children[0].text == 'x'
	assert parse('<pre>&NewLine;x</pre>').root.children[0].text == 'x'
	assert parse('<pre>\n&#10;x</pre>').root.children[0].text == '&#10;x' // only the first
}

fn test_bang_dash_dash_ends_a_comment_and_a_bom_is_dropped() {
	r := parse('<div><!-- a --!><b>x</b></div>').root
	assert r.children.map(it.kind) == [NodeKind.comment, .element]
	assert parse('\xef\xbb\xbf<div>x</div>').root.tag == 'div'
}

fn test_empty_interpolation_is_an_error() {
	expect_error('<p>a {{ }} b</p>', 'empty {{ }}', 'line 1, col 6')
}

fn test_parse_html_folds_names_and_keeps_the_first_duplicate() {
	t := parser.parse_html('<DIV><P tabIndex="0" a="1" a="2">x</P><keygen><svg viewBox="0 0 1 1"></svg></DIV>') or {
		panic(err)
	}
	p := t.root.children[0]
	assert t.root.tag == 'div' && p.tag == 'p'
	assert p.attrs.map('${it.name}=${it.value}') == ['tabindex=0', 'a=1']
	assert t.root.children[1].tag == 'keygen' && t.root.children[1].children.len == 0 // void
	assert t.root.children[2].attrs[0].name == 'viewBox' // SVG keeps its case
}

// --- @else-if / @else (roadmap 4) ---------------------------------------------

fn test_parses_else_if_and_else_branches() {
	kids := parse('<div><p @if="a">1</p><p @else-if="b > 1">2</p><p @else>3</p></div>').root.children
	assert kids.len == 3
	assert !kids[0].is_else && (kids[0].cond or { panic('no @if') }).expr == 'a'
	assert kids[1].is_else && (kids[1].cond or { panic('no @else-if') }).expr == 'b > 1'
	assert kids[2].is_else && kids[2].cond == none
}

fn test_else_follows_its_if_past_whitespace_and_comments_only() {
	parse('<div>\n  <p @if="a">1</p>\n  <!-- or -->\n  <p @else>2</p>\n</div>')
	expect_error('<div><p @if="a">1</p> or <p @else>2</p></div>', '@else', 'must directly follow')
	expect_error('<div><p @if="a">1</p><b>x</b><p @else-if="b">2</p></div>', 'must directly follow')
	expect_error('<div><p @if="a">1</p>{{ x }}<p @else>2</p></div>', 'must directly follow')
	expect_error('<div><p @else>2</p></div>', 'must directly follow')
	// @else ends the chain
	expect_error('<div><p @if="a">1</p><p @else>2</p><p @else>3</p></div>', 'must directly follow')
	expect_error('<div><p @if="a">1</p><p @else>2</p><p @else-if="b">3</p></div>', 'must directly follow')
	// a chain does not reach into a child, or out of its parent
	expect_error('<div><p @if="a"><b @else>1</b></p></div>', 'must directly follow')
	expect_error('<div><section><p @if="a">1</p></section><p @else>2</p></div>', 'must directly follow')
}

fn test_else_takes_no_value_and_else_if_needs_one() {
	expect_error('<div><p @if="a">1</p><p @else="b">2</p></div>', '@else', 'takes no value')
	expect_error('<div><p @if="a">1</p><p @else-if>2</p></div>', '@else-if', 'needs a value')
	// with a space it would be a plain @else beside an attribute called `if`
	expect_error('<div><p @if="a">1</p><p @else if="b">2</p></div>', 'write @else-if')
	expect_error('<div><p @if="a">1</p><Badge @else if="b"/></div>', 'write @else-if')
	expect_error('<div><p @if="a">1</p><p @else-if=" ">2</p></div>', '@else-if', 'needs a value')
}

fn test_an_element_takes_one_conditional_directive_and_none_with_for() {
	expect_error('<div><p @if="a" @else>1</p></div>', 'one of @if, @else-if and @else')
	expect_error('<div><p @if="a">1</p><p @else-if="b" @else>2</p></div>', 'one of @if, @else-if and @else')
	expect_error('<div><p @if="a" @if="b">1</p></div>', 'one of @if, @else-if and @else')
	expect_error('<ul><li @for="x in xs" @if="x">1</li></ul>', 'both @for and @if/@else')
	expect_error('<ul><li @if="a">1</li><li @else @for="x in xs">1</li></ul>', 'both @for and @if/@else')
}

fn test_a_component_can_be_a_branch() {
	kids := parse('<div><Spinner @if="busy" /><Table @else :rows="rows" /></div>').root.children
	assert kids.map(it.kind) == [NodeKind.component, .component]
	assert !kids[0].is_else && kids[1].is_else
}
