// Phase 04 — Component model: pair the file triplet, resolve refs, EMIT PLAIN V.
//
// GOAL: a component is three co-located files sharing a basename — `name.v`
// (logic: the @[vcsr.Component] struct + signals + handlers), `name.html` (template),
// `name.css` (styles, optional). vcsr pairs them, resolves the template's
// references against the struct's fields/methods, and GENERATES `name.gen.v`:
// plain V implementing `view()`/`style()` that imports only the vcsr runtime.
//
// This phase is where "no V compiler changes" is enforced: the generated output
// must contain NO `$vui`/`$css`/`$`-builtins — just ordinary V.
// See ../docs/ARCHITECTURE.md.
module main

import vcsr.component { HoistDecision, analyze }
import vcsr.css

// A component fixture: the three files' contents. `analyze` is what vcsr does
// after reading them off disk (paired by basename).
const counter_v = '
@[vcsr.Component]
pub struct Counter {
mut:
	count vcsr.Signal[int] = signal(0)
}
pub fn (mut c Counter) inc() { c.count.update(fn (n int) int { return n + 1 }) }
'
const counter_html = '<main class="counter"><h1>{{ count }}</h1><button @click="inc">+1</button></main>'
const counter_css = '.counter { display: grid; } .muted { color: #888; }'

fn counter() component.Component {
	return analyze(
		v:    counter_v
		html: counter_html
		css:  counter_css
	) or { panic(err) }
}

// --- pairing + struct analysis ---------------------------------------------

fn test_extracts_struct_and_fields() {
	c := counter()
	assert c.name == 'Counter'
	assert c.signal_field('count')!.typ == 'int'
	assert c.has_method('inc')
}

// component_name is the struct vcsr takes for the component of a logic file.
fn component_name(v string) string {
	c := analyze(v: v, html: '<p>x</p>') or { return err.msg() }
	return c.name
}

fn test_the_mark_says_which_struct_is_the_component() {
	// every way V reads the mark, with the import that gives it that name
	for file in [
		'import vcsr\n#\n@[vcsr.Component]',
		'import vcsr { signal }\n#\n@[vcsr.Component; heap]',
		'import vcsr\n#\n@[heap; vcsr.Component]',
		'import vcsr\n#\n@[heap;\n\tvcsr.Component]',
		'import vcsr\n#\n@[heap\n\tvcsr.Component]',
		'import vcsr\n#\n@[vcsr.Component\n\theap]',
		'import vcsr\n#\n@[heap vcsr.Component]',
		'import vcsr\n#\n@[vcsr.Component, heap]',
		'import vcsr\n#\n@[vcsr.Component()]',
		'import vcsr\n#\n@[vcsr.Component (); heap]',
		"import vcsr\n#\n@[deprecated: 'x'; vcsr.Component]",
		"import vcsr\n#\n@[deprecated: 'use New'\n\tvcsr.Component]", // V takes one value, then a name
		"import vcsr\n#\n@[table: 'todos' vcsr.Component]",
		'import vcsr\n#\n@[table: todos vcsr.Component]',
		"import vcsr\n#\n@[Route(path: '/') vcsr.Component]",
		"import vcsr\n#\n@[Route(methods: ['GET', 'PUT']); vcsr.Component]",
		"import vcsr\n#\n@[Tag(kind: 'x') vcsr.Component()]",
		'import vcsr\n#\n@[heap; if debug ?; vcsr.Component]',
		'import vcsr\n#\n@[heap; if debug ? vcsr.Component]',
		'import vcsr\n#\n@[heap; if debug ? && (linux || macos)\n\tvcsr.Component]',
		'import vcsr\n#\n@[vcsr.Component]\n@[heap]',
		'import vcsr as ui\n#\n@[ui.Component]',
		'import vcsr as ui\n#\n@[vcsr.Component]',
		'import vcsr as it\n#\n@[it.Component]',
		'import vcsr as ui { Component }\n#\n@[Component]',
		'import someone.vcsr as ui\n#\n@[ui.Component]',
		'import vcsr { Component, signal }\n#\n@[Component]',
		'import vcsr {\n\tComponent\n\tsignal\n}\n#\n@[Component]',
		'import vcsr\n#\n@[component]', // before V refused undeclared attributes
	] {
		v := file.replace('#', 'struct Item { id int }') + '\nstruct List { size int }'
		assert component_name(v) == 'List', v
		assert component_name(v.replace('\n', '\r\n')) == 'List', v
	}
	// on the line of something else
	assert component_name('struct Item { id int } @[vcsr.Component] struct List { size int }') == 'List'
	assert component_name('struct Item { id int }\n/* a list */ @[vcsr.Component]\nstruct List { size int }') == 'List'
}

fn test_another_library_s_component_is_not_the_mark() {
	for file in ['import ecs\n@[ecs.Component]', 'import ecs { Component }\n@[Component]',
		'import vcsr as ui\nimport ecs as x\n@[x.Component]', "import vcsr\n@[table: 'vcsr.Component']",
		'import vcsr\n@[like: vcsr.Component]', 'import vcsr.router { Component }\n@[Component]',
		'import vcsr { signal }\nimport ecs { Component }\n@[Component]',
		'import vcsr { Component }\n@[like: ecs.Component]'] {
		v := file + '\nstruct Position { x int }\n@[vcsr.Component]\nstruct List { size int }'
		assert component_name(v) == 'List', v
	}
	// nor is the name of an argument, of an attribute that has a value, or of a condition
	for group in ["Route(path: '/', component: 'list')", "Route('/', component)", 'Route(component)',
		"component: 'list'", "component('list')", 'if component ?', 'if !component ?',
		'inline; if debug && component ?', 'inline; if debug || component ?',
		'inline; if (component ?) && linux', 'inline, if linux && (component ?)'] {
		v := 'import vcsr\n@[${group}]\nfn f() {}\nstruct Position { x int }\n@[vcsr.Component]\nstruct List { size int }'
		assert component_name(v) == 'List', v
	}
}

fn test_only_code_is_read_for_the_component() {
	// a mark or a struct that a comment or a string mentions is neither
	mark := '@[vcsr.Component]'
	for v in [
		'struct Item { id int }\n// ${mark}\n${mark}\nstruct List { size int }',
		'/*\n${mark}\n/* nested */\n${mark}\n//*/\nstruct Item { id int }\n${mark}\nstruct List { size int }',
		"const help = '\n${mark}\n'\nstruct Item { id int }\n${mark}\nstruct List { size int }",
		'${mark}\n// List is the struct that holds the items.\nstruct List { size int }',
		'${mark} // the struct vcsr renders\npub struct List { size int }',
	] {
		assert component_name(v) == 'List', v
	}
	// what has a quote or a comment in it that is none: the comment after it is one
	for line in ["const path = r'c:\\'", 'const path = r"c:\\"', "const quote = `'`", 'const s = "it\'s"',
		"const s = 'it\\'s'", "const s = 'a \${'b'}'", "const s = c'\${'", "const s = js'\\'\${'b'}'",
		'#flag -DVERSION=\\"1.2', "#include <math.h> # It's C's", '#flag -I/src/*',
		'#include "struct.h"'] {
		assert component_name('${line}\n// ${mark}\nstruct Item { id int }\n${mark}\nstruct List { size int }') == 'List', line
	}
	// a keyword may touch a quote, and a backslash ends a raw string, inside `${}` too
	for line in ["fn a() string { return'it\\'s' }", "fn a() bool { return'a'in['b'] }",
		"fn a() { assert'a' == 'a' }", "const s = if ok {'a'}else{'b'}",
		"const s = '\${p.replace(r'\\', '/')}'", "const s = '\${p.split(r'\\')[0]:-9s}'"] {
		assert component_name('${line}\n// ${mark}\nstruct Item { id int }\n${mark}\nstruct List { size int }') == 'List', line
	}
	// a file cut short is V's to report
	for tail in ['fn (l List', 'fn (l List) add(', "const s = 'open", "const s = r'open", 'const s = "\\',
		'/* open', '// end', '#flag -lm', '/', '@[', '@[heap'] {
		assert component_name('${mark}\nstruct List { size int }\n${tail}') == 'List', tail
		assert component_name('struct List { size int }\n${tail}') == 'List', tail
	}
	// so is a quote or an end of comment that is missing: what comes after is still read
	for open in ["fn (l List) add() { l.set('new) }", '/* add', 'fn (l List) add() { l.s#[1..] }'] {
		c := analyze(v: '${mark}\nstruct List {}\n${open} fn (l List) clear() {}', html: '<p>x</p>')!
		assert c.has_method('clear'), open
	}
	// also where a later quote, or an apostrophe in a comment, seems to be the missing one
	for clear in ["{ l.set('') }", "{ l.set('') } // it's empty", "{ l.set('/x') } // the items' end",
		"{ l.set('/x/*') }", "{ l.set('a', 'b') }"] {
		c := analyze(
			v:    "${mark}\nstruct List {}\nfn (l List) add() { l.set('new) }\nfn (l List) clear() ${clear}\n"
			html: '<p>x</p>'
		)!
		assert c.has_method('clear'), clear
	}
	// a raw string is no field, nor is a C one
	lines := analyze(
		v:    "${mark}\nstruct List {\n\tre string = 'a' +\n\t\tr'\\d+' + 'b'\n\tcs string = 'a' +\n\t\tc'x' + 'b'\n\tof map[string]int = {'a': 1}\n\tn int\n}"
		html: '<p>{{ re }}</p>'
	)!
	assert lines.resolves_ref('cs') && !lines.resolves_ref('r') && !lines.resolves_ref('c')
	assert lines.resolves_ref('of') && lines.resolves_ref('n')
	// nor is what is commented out part of the struct
	c := analyze(
		v:    "${mark}\nstruct List {\n\tend string = '}' // a }\n\t// old int\n\tn int /* how\n\tmany */ size int\n}\n// fn (l List) gone() {}\nfn (l List) add() {}"
		html: '<p @click="add">{{ size }}</p>'
	)!
	assert c.resolves_ref('end') && !c.resolves_ref('old')
	assert c.has_method('add') && !c.has_method('gone')
}

fn test_template_refs_resolve_against_struct() {
	c := counter()
	// {{ count }} resolves to the `count` signal field; @click="inc" to the method
	assert c.resolves_ref('count')
	assert c.resolves_handler('inc')
}

fn test_unknown_reference_is_compile_error() {
	analyze(v: counter_v, html: '<h1>{{ nope }}</h1>', css: '') or {
		assert err.msg().contains('nope') && err.msg().contains('Counter')
		return
	}
	assert false, 'expected an unknown-reference error'
}

fn test_unknown_handler_is_compile_error() {
	analyze(v: counter_v, html: '<button @click="missing">x</button>', css: '') or {
		assert err.msg().contains('missing')
		return
	}
	assert false, 'expected an unknown-handler error'
}

fn test_missing_html_file_is_error() {
	analyze(v: counter_v, html: '', css: '') or {
		assert err.msg().contains('template')
		return
	}
	assert false, 'expected a missing-template error'
}

// --- codegen: PLAIN V, no compiler builtins --------------------------------

fn test_emits_gen_v_with_view_and_style() {
	gen := counter().codegen()!
	assert gen.filename == 'counter.gen.v'
	assert gen.source.contains('fn (mut c Counter) view() runtime.View')
	assert gen.source.contains('fn (c Counter) style() string')
}

fn test_generated_code_has_no_compiler_builtins() {
	// the whole point of the file-based design: NO $vui / $css / $-builtins
	src := counter().codegen()!.source
	assert !src.contains('\$vui')
	assert !src.contains('\$css')
	assert !src.contains('\$') // no comptime builtin of any kind
}

fn test_generated_code_imports_only_runtime() {
	src := counter().codegen()!.source
	assert src.contains('import vcsr.runtime')
	// it must compile with stock V — no special compiler support
	assert counter().codegen()!.compiles_with_stock_v
}

fn test_generated_view_embeds_static_skeleton() {
	src := counter().codegen()!.source
	// the static HTML skeleton is embedded as a plain string constant
	// every element carries the component's scope attribute (the counter has a .css)
	a := css.scope_attr('Counter')
	assert src.contains('\'<main class="counter" ${a}><h1 ${a}></h1><button ${a}>+1</button></main>\'')
}

fn test_style_is_scoped_to_the_markup() {
	// the scoped rule requires the attribute the markup carries; `.muted` is
	// used by no element of the template, so it is tree-shaken
	src := counter().codegen()!.source
	a := css.scope_attr('Counter')
	assert src.contains("css:   '.counter[${a}]{display: grid;}'")
	assert src.contains("return '.counter[${a}]{display: grid;}'") // style()
	assert !src.contains('.muted')
}

fn test_dynamic_class_keeps_every_rule_and_no_css_means_no_attribute() {
	c := analyze(v: counter_v, html: '<main :class="count">x</main>', css: counter_css)!
	assert c.codegen()!.source.contains('.muted[')
	plain := analyze(v: counter_v, html: '<main class="counter">x</main>')!
	assert plain.tmpl.html == '<main class="counter">x</main>'
}

fn test_class_bindings_become_toggle_and_classes_slots() {
	c := analyze(v: counter_v, html: '<main class="a" class:on="count > 0" :class="\'b\'">x</main>')!
	assert c.tmpl.slots.map(it.kind.str()) == ['toggle', 'classes']
	assert c.tmpl.html == '<main class="a">x</main>' // the static class stays
	src := c.codegen()!.source
	assert src.contains("runtime.SlotDesc{ kind: .toggle, path: []int{}, name: 'on' }")
	assert src.contains("runtime.SlotDesc{ kind: .classes, path: []int{}, name: 'a on' }")
	assert src.contains('return c.count.get() > 0')
	assert src.contains('runtime.bind_classes_ctx(mut ins, 1,')
}

// --- composition + hoisting -------------------------------------------------

fn test_detects_child_composition() {
	c := analyze(
		v:    '@[vcsr.Component]\npub struct Page {}'
		html: '<main><Button label="ok" /></main>'
		css:  ''
	)!
	assert 'Button' in c.children
}

fn test_shared_component_is_hoisted_to_core() {
	d := component.decide_hoist(name: 'Button', used_by_routes: ['/', '/todos'])
	assert d == HoistDecision.core
}

fn test_single_route_component_stays_local() {
	d := component.decide_hoist(name: 'ReportRow', used_by_routes: ['/reports'])
	assert d == HoistDecision.route_local
}

// --- codegen for text parts, the shared lexer, and anchors -------------------

const greet_v = '
@[vcsr.Component]
struct Greet {
mut:
	name vcsr.Signal[string] = signal("V")
	n    vcsr.Signal[int] = signal(1)
}
fn (mut g Greet) label() string { return "x" }
'

fn greet_src(html string) string {
	c := analyze(v: greet_v, html: html) or { panic(err) }
	return c.codegen() or { panic(err) }.source
}

fn test_codegen_concatenates_text_parts() {
	src := greet_src('<p>Hello {{ name }}, n={{ n }}!</p>')
	assert src.contains("return 'Hello ' + runtime.to_str(g.name.get()) + ', n=' + runtime.to_str(g.n.get()) + '!'")
}

fn test_codegen_qualifies_inside_string_interpolation_and_skips_keywords() {
	src := greet_src("<p>{{ 'hi \${name} \${label}' }} {{ int(n) < 10 }}</p>")
	assert src.contains(":= 'hi \${g.name.get()} \${g.label()}'\n")
	assert src.contains(':= int(g.n.get()) < 10\n')
}

fn test_comments_stay_out_of_the_generated_code() {
	src := greet_src('<p @click="name.set(label()) // again">{{ n /* how many :( */ + 1 }} {{ name // whose }}</p>')
	assert src.contains(':= g.n.get()   + 1\n')
	assert src.contains('runtime.to_str(g.name.get())') // a `//` would take the `)`
	assert src.contains('g.name.set(g.label())')
	assert !src.contains('again') && !src.contains('many') && !src.contains('whose')
	shop_error('<p>{{ /* later */ }}</p>', '`/* later */` is only a comment')
}

// a handler that is only a name is a method to call, and a @bind is a signal: also with a
// comment beside them
fn test_a_comment_beside_a_name_changes_nothing() {
	for handler in ['label', 'label /* ten times */', 'label // ten times', '/*/ x */ label'] {
		assert greet_src('<p @click="${handler}"></p>').contains('\tg.label()\n'), handler
	}
	for target in ['name', 'name // who', '/* who */ name'] {
		src := greet_src('<input @bind="${target}">')
		assert src.contains('runtime.give_value(field, g.name.get())'), target
		assert src.contains('g.name.set(runtime.typed(g.name.peek(), v))'), target
	}
	shop_error('<p><b @for="x in items" @click="x /* it */"></b></p>', '`x` is a variable of a @for, and not a handler')
}

fn test_codegen_escapes_dollar_in_literal_text() {
	src := greet_src('<p>Cost: $5 for {{ name }}</p>')
	assert src.contains("'Cost: \\$5 for '")
}

fn test_codegen_emits_anchors_for_text_beside_elements() {
	src := greet_src('<p>{{ name }} <b>!</b></p>')
	assert src.contains("html:  '<p><!----> <b>!</b></p>'")
	assert src.contains('runtime.SlotDesc{ kind: .text, path: []int{}, anchor: 0 }')
}

fn test_compiles_with_stock_v_ignores_interpolation_and_escaped_dollar() {
	c := analyze(v: greet_v, html: "<p>Cost: $5 {{ 'x\${name}' }}</p>") or { panic(err) }
	assert c.codegen()!.compiles_with_stock_v
}

// --- review of #15: regressions (#18 #22 #23 #24 #30) ------------------------

const kw_v = '
@[vcsr.Component]
struct Field {
mut:
	type  string = "text"
	it    int    = 7
	items vcsr.Signal[[]int] = signal([1, 2])
}
'

fn test_fields_named_like_soft_keywords_are_qualified() {
	// #22: V accepts `type`, `it`, … as field names; only where V reads them
	// as syntax (a cast, `it` inside filter/map/…) do they stay bare
	c := analyze(
		v:    kw_v
		html: '<div><input :type="type"><p>{{ it }} {{ items.filter(it > 1).len }} {{ int(it) }}</p></div>'
	) or { panic(err) }
	src := c.codegen()!.source
	assert src.contains('return runtime.to_str(f.type)')
	assert src.contains('runtime.to_str(f.it) + ')
	assert src.contains(':= f.items.get().filter(it > 1).len\n')
	assert src.contains('runtime.to_str(int(f.it))')
}

fn test_format_specifiers_are_left_alone_by_codegen() {
	// #23: `:.2f` is not a reference (and not rewritten when a field shares its letter)
	src := analyze(
		v:    '@[vcsr.Component]\nstruct Cart {\nmut:\n\tprice vcsr.Signal[f64] = signal(1.5)\n\tf int\n\tx int\n}'
		html: "<p>{{ '\${price:.2f} \${x:x}' }}</p>"
	)!.codegen()!.source
	assert src.contains(":= '\${c.price.get():.2f} \${c.x:x}'\n")
}

fn test_signals_interpolated_in_a_handler_are_read() {
	// #24: inside `${}` a signal is always its value, even in an event handler
	src := greet_src('<button @click="name.set(\'Hello \${name} (\${n + 1})!\')">x</button>')
	assert src.contains("g.name.set('Hello \${g.name.get()} (\${g.n.get() + 1})!')")
}

fn test_literal_dollar_words_in_user_strings_still_compile_with_stock_v() {
	// #30: `$USD` inside a string literal is text, not a comptime builtin
	for html in ["<p>{{ 'Price: \$USD' }}</p>", '<p :title="\'hi \$name\'">{{ name }}</p>'] {
		c := analyze(v: greet_v, html: html) or { panic(err) }
		assert c.codegen()!.compiles_with_stock_v, html
	}
}

fn test_no_component_tag_survives_in_the_skeleton() {
	// the COMPONENTS.md invariant (#18): the browser never sees `<Button>`
	c := analyze(
		v:    '@[vcsr.Component]\npub struct Page {}'
		html: '<main><Link to="/">Home</Link><Button label="ok" /><p>x</p></main>'
	)!
	assert c.tmpl.html == '<main><!----><!----><p>x</p></main>'
	assert c.children == ['Link', 'Button']
}

// --- second review of #15 -------------------------------------------------------

fn test_a_signal_is_read_unless_its_own_api_follows() {
	// an explicit .get() is not doubled; a handler argument is the value; the
	// signal stays a Signal before .set/.update/.get/.peek
	src := greet_src('<div><p>{{ name.get() }}</p><button @click="name.set(\'Hi \${name.get()}, \${n}!\')">a</button><i @click="name.set(label())">b</i></div>')
	assert src.contains('return runtime.to_str(g.name.get())')
	assert src.contains("g.name.set('Hi \${g.name.get()}, \${g.n.get()}!')")
	assert src.contains('g.name.set(g.label())')
	assert !src.contains('.get().get()')
	bind_src := greet_src('<input @bind="name">')
	assert bind_src.contains('runtime.give_value(field, g.name.get())')
	assert bind_src.contains('g.name.set(runtime.typed(g.name.peek(), v))')
}

// V takes `sig.get() * 2` for an int where it is the argument of a generic fn, so a
// decimal would lose its fraction: a value that is not a plain name goes by a variable
fn test_a_computed_value_goes_through_a_variable() {
	src := greet_src('<p :title="n * 2">{{ n }} {{ n + 1 }} {{ n * 2 }}</p>')
	assert fn_src(src, 'greet_slot0_get') == '(ctxp voidptr) string {
	mut g := unsafe { &Greet(ctxp) }
	value0 := g.n.get() * 2
	return runtime.to_str(value0)'
	assert fn_src(src, 'greet_slot1_get') == "(ctxp voidptr) string {
	mut g := unsafe { &Greet(ctxp) }
	value0 := g.n.get() + 1
	value1 := g.n.get() * 2
	return runtime.to_str(g.n.get()) + ' ' + runtime.to_str(value0) + ' ' + runtime.to_str(value1)"
}

// --- events and form fields (roadmap 6) ------------------------------------------

fn test_a_handler_reads_the_event_it_is_for() {
	src := greet_src('<input @input="name.set($event.value + \'\${$event.key}\')" @blur="name.set(\'\')">')
	assert fn_src(src, 'greet_slot0_evt') == "(ctxp voidptr) {
	mut g := unsafe { &Greet(ctxp) }
	event := runtime.event()
	g.name.set(event.value + '\${event.key}')"
	assert !fn_src(src, 'greet_slot1_evt').contains('runtime.event()') // it asks nothing of it
	// a loop variable called event stays the user's
	rows := shop_src('<ul><li @for="event in items" @click="buy(event.id + $event.value.len)">x</li></ul>')
	assert rows.contains('event_ := runtime.event()')
	assert rows.contains('s.buy(event.id + event_.value.len)')
}

fn test_the_event_is_only_for_handlers() {
	for html in ['<p>{{ $event.value }}</p>', '<p :title="$event.key">x</p>',
		'<div><b @if="$event.checked">x</b></div>', '<input @bind="$event.value">'] {
		analyze(v: greet_v, html: html) or {
			assert err.msg().contains('$event') && err.msg().contains('handler'), err.msg()
			continue
		}
		assert false, html
	}
}

fn test_modifiers_and_keys_go_with_the_slot() {
	src := greet_src('<input @keydown.ctrl.enter.esc.prevent.stop="label()" @submit.prevent>')
	assert src.contains(".event, path: []int{}, name: 'keydown', mods: 'ctrl prevent stop', keys: 'Enter\\nEscape' }")
	assert src.contains(".event, path: []int{}, name: 'submit', mods: 'prevent' }")
}

fn test_flags_and_shown_values_are_bound_as_such() {
	src := greet_src('<input :disabled="n > 1" :value="name" :checked="n == 0">')
	assert src.contains('runtime.bind_flag_ctx(mut ins, 0, voidptr(&g), greet_slot0_get)')
	assert fn_src(src, 'greet_slot0_get') == '(ctxp voidptr) bool {
	mut g := unsafe { &Greet(ctxp) }
	return g.n.get() > 1'
	assert src.contains('runtime.bind_shown_ctx(mut ins, 1, voidptr(&g), greet_slot1_give)')
	assert fn_src(src, 'greet_slot1_give') == '(ctxp voidptr, field voidptr) {
	mut g := unsafe { &Greet(ctxp) }
	runtime.give_value(field, g.name.get())'
	assert src.contains('runtime.bind_flag_ctx(mut ins, 2, voidptr(&g), greet_slot2_get)')
	twice := greet_src('<input type="range" :value="n * 2">') // by a variable: V would say int
	assert fn_src(twice, 'greet_slot0_give') == '(ctxp voidptr, field voidptr) {
	mut g := unsafe { &Greet(ctxp) }
	value0 := g.n.get() * 2
	runtime.give_value(field, value0)'
}

const sign_up_v = '
import vcsr
import store { Plan }

type Agreed = bool
type Years = int

struct Guest {
	name  string
	diet  &vcsr.Signal[Diet]
	table ?int
	seen  bool
}

enum Diet {
	any
	vegan
}

@[vcsr.Component]
struct SignUp {
	type  string = "new"
	title string
	open  bool
	agree Agreed
	check fn () bool
mut:
	mail   &vcsr.Signal[string]          = vcsr.signal("")
	age    &vcsr.Signal[int]             = vcsr.signal(0)
	years  &vcsr.Signal[Years]           = vcsr.signal(Years(0))
	yes    &vcsr.Signal[bool]            = vcsr.signal(false)
	ok     &vcsr.Signal[Agreed]          = vcsr.signal(Agreed(false))
	diet   &vcsr.Signal[Diet]            = vcsr.signal(Diet.any)
	plan   &vcsr.Signal[Plan]            = vcsr.signal(Plan.free)
	when   &vcsr.Signal[store.Day]       = vcsr.signal(store.Day.monday)
	tags   &vcsr.Signal[[]string]        = vcsr.signal([]string{})
	costs  &vcsr.Signal[map[string]int]  = vcsr.signal(map[string]int{})
	first  &vcsr.Signal[Guest]           = vcsr.signal(Guest{})
	letter &vcsr.Signal[rune]            = vcsr.signal(`a`)
	maybe  &vcsr.Signal[?string]         = vcsr.signal(?string(none))
	guests []Guest
	others Others
}

fn (mut s SignUp) send() {}
fn (mut s SignUp) log(words ...string) {}
fn (mut s SignUp) key(e vcsr.DomEvent) {}
fn (mut s SignUp) move(from int, to fn (a int, b int) int) {}
fn (mut s SignUp) seat(at int,
) {}
fn (s &SignUp) ready() bool { return true }
fn (s &SignUp) left(of int) int { return of }
fn (s &SignUp) note_of(g Guest) &vcsr.Signal[string] { return s.mail }
'

fn sign_up(html string) string {
	return sign_up_with(sign_up_v, html)
}

fn sign_up_with(src string, html string) string {
	c := analyze(v: src, html: html) or { return err.msg() }
	c.codegen() or { return err.msg() }
	return ''
}

// V would refuse these too, but it says so of the generated file
fn test_a_bind_needs_a_signal_that_a_field_can_write() {
	// (the field called `type` does not make `string` the name of another type)
	for target in ['mail', 'age', 'years', 'yes', 'diet', 'plan', 'when', 'note_of(guests[0])',
		'guests[0].diet', 'others.mail', 'others.find(3)'] {
		assert sign_up('<p><input @bind="${target}"></p>') == '', target
	}
	assert sign_up('<ul><li @for="g in guests"><input @bind="g.diet"></li></ul>') == ''
	assert sign_up('<ul><li @for="o in others.all()"><input @bind="o"><input @bind="o.name"></li></ul>') == ''
	for target, typ in {
		'title':          'string'
		'first.name':     'string'
		'guests':         '[]Guest'
		'guests[0].name': 'string'
		'tags.len':       'int'
		'age.get()':      'int'
		'ready()':        'bool'
	} {
		msg := sign_up('<p>\n<input @bind="${target}"></p>')
		assert msg.starts_with('@bind="${target}": `${target}` has type ${typ}, and a field writes to a signal'), msg
		assert msg.ends_with('(component SignUp, line 2, col 1 of the template)'), msg
	}
	for source, target in {
		'title in tags':    'title' // the variable, and not the field
		'g in guests':      'g.name'
		'(i, g) in guests': 'i'
	} {
		msg := sign_up('<ul><li @for="${source}"><input @bind="${target}"></li></ul>')
		assert msg.contains('a field writes to a signal'), msg
	}
	for target in ['tags', 'costs', 'first', 'letter', 'maybe'] {
		msg := sign_up('<p><input @bind="${target}"></p>')
		assert msg.contains('@bind="${target}": the signal holds a ') && msg.contains('an enum'), msg
	}
}

// `{{ g.diet }}` would show `&vcsr.Signal[Diet]{…`
fn test_a_signal_in_something_is_not_its_value() {
	for ok in ['mail', 'mail.get()', 'guests[0].diet.get()', 'guests[0].diet.get() == .any',
		'note_of(guests[0]).get()', 'others.mail', 'guests[0].name'] {
		assert sign_up('<p :title="${ok}">{{ ${ok} }}</p>') == '', ok
	}
	for bad in ['guests[0].diet', 'note_of(guests[0])'] {
		assert sign_up('<p>{{ ${bad} }}</p>').starts_with('{{ ${bad} }}: this is a signal, and what it holds is ${bad}.get() (component'), bad
		assert sign_up('<p :title="${bad}"></p>').starts_with(':title="${bad}": this is a signal'), bad
	}
	msg := sign_up('<ul><li @for="g in guests" :key="g.diet"></li></ul>')
	assert msg.starts_with(':key="g.diet": this is a signal'), msg
}

fn test_a_checkbox_needs_a_bool() {
	for target in ['yes', 'ok', 'others.mail'] {
		assert sign_up('<p><input type="checkbox" @bind="${target}"></p>') == '', target
	}
	for target in ['age', 'mail', 'diet'] {
		msg := sign_up('<p><input TYPE="CheckBox" @bind="${target}"></p>')
		assert msg.contains('@bind="${target}": a checkbox is on or off'), msg
	}
	assert sign_up('<p><input type="radio" value="any" @bind="diet"></p>') == ''
}

fn test_a_condition_is_true_or_false() {
	html := {
		'@if':       '<p><b @if="?"></b></p>'
		'@else-if':  '<p><b @if="open"></b><b @else-if="?"></b></p>'
		':disabled': '<p><input :disabled="?"></p>'
		':CHECKED':  '<p><input :CHECKED="?"></p>'
		'class:on':  '<p class:on="?"></p>'
	}
	for what, page in html {
		for ok in ['open', '!open', 'agree', 'yes', 'yes.get()', 'ready', 'ready()', '!ready()',
			'first.seen', 'guests[0].seen', 'age > 1', 'tags.len > 0 && open', 'left(1) + 2 > age',
			"title == ''", 'check()', 'others.mail', 'true', "'a' in tags", '(age > 1)',
			'if open { true } else { false }'] {
			assert sign_up(page.replace('?', ok)) == '', '${what}="${ok}"'
		}
		for bad, typ in {
			'title':              'string'
			'!title':             'string'
			'tags.len':           'int'
			'age':                'int'
			'years /* of age */': 'Years'
			'guests[0].table':    '?int'
			'left(1)':            'int'
			'mail.get()':         'string'
			"'yes'":              'string'
		} {
			msg := sign_up(page.replace('?', bad))
			assert msg.starts_with('${what}="') && msg.contains('has type ${typ} (component SignUp'), '${what}="${bad}": ${msg}'
		}
	}
	assert sign_up('<p :hidden="!"></p>').contains(':hidden="!": there is nothing after the !')
	// where it is no condition, any type goes
	assert sign_up('<p :title="title" :aria-busy="age"><svg :hidden="title"></svg></p>') == ''
	assert sign_up('<ul><li @for="o in others.all()"><b @if="o"></b></li></ul>') == '' // V knows
}

fn test_a_method_that_gives_nothing_is_no_value() {
	src := sign_up_v + '\nfn (mut s SignUp) save() ! {}\nfn (mut s SignUp) find() ? {}\n'
	for call in ['save()', 'find()'] {
		what := 'this is true or false, and `${call}` has type '
		for html, want in {
			'<p :hidden="${call}"></p>':      what
			'<p><b @if="!${call}"></b></p>':  what
			'<p><input @bind="${call}"></p>': '`${call}` gives nothing'
		} {
			assert sign_up_with(src, html).contains(want), html
		}
	}
}

// a name that is in another file may be one for `bool`: V knows
fn test_a_type_of_another_file_is_left_to_v() {
	src := '
import vcsr
import store

struct Row {
	on Flag
}

@[vcsr.Component]
struct Page {
	plain Flag
	other store.Flag
	flag  &vcsr.Signal[Flag]       = vcsr.signal(Flag(false))
	far   &vcsr.Signal[store.Flag] = vcsr.signal(store.Flag(false))
	rows  []Row
}

fn (p &Page) is_on() Flag { return p.plain }
'
	for ok in ['plain', 'other', 'flag', '!flag', 'far', 'rows[0].on', 'is_on()'] {
		analyze(v: src, html: '<p><b @if="${ok}" :hidden="${ok}" class:on="${ok}"></b></p>')!.codegen()!
	}
	for ok in ['flag', 'far'] {
		analyze(v: src, html: '<p><input type="checkbox" @bind="${ok}"></p>')!.codegen()!
	}
	// but this one is a type of the file
	analyze(v: src, html: '<p :hidden="rows[0]"></p>') or {
		assert err.msg().contains('has type Row'), err.msg()
		return
	}
	assert false
}

fn test_a_handler_gives_its_method_what_it_takes() {
	for ok in ['send', 'send()', 'log', 'key($event)', 'move(1, others.sum)', 'yes.set(true)',
		'others.go()'] {
		assert sign_up('<p @click="${ok}"></p>') == '', ok
	}
	assert sign_up('<p @click="others.go"></p>').starts_with('@click="others.go": this only names a method')
	one := sign_up('<p @keydown.enter="key"></p>')
	assert one.starts_with('@keydown="key": `key` takes an argument: write what it gets, as in key($event)'), one
	assert sign_up('<p @click="move"></p>').contains('`move` takes 2 arguments: write what it gets, as in move(…)')
	assert sign_up('<p @click="seat"></p>').contains('`seat` takes an argument')
	for field in ['title', 'mail', 'check'] {
		assert sign_up('<p @click="${field}"></p>').contains('@click="${field}": `${field}` is not a method of SignUp'), field
	}
}

const kw_member_v = '
@[vcsr.Component]
struct Nav {
mut:
	match vcsr.Signal[string] = signal("final")
	module string = "core"
}
fn (mut n Nav) go(p string) {}
'

fn test_members_named_like_hard_keywords_are_qualified() {
	src := analyze(
		v:    kw_member_v
		html: '<div><p :title="module">{{ match }}</p><button @click="go(\'/about\')">x</button></div>'
	)!.codegen()!.source
	assert src.contains('runtime.to_str(n.module)')
	assert src.contains('runtime.to_str(n.match.get())')
	assert src.contains("n.go('/about')")
}

fn test_unknown_type_or_it_reference_is_a_vcsr_error() {
	for html in ['<p :title="type">x</p>', '<p>{{ it }}</p>'] {
		analyze(v: greet_v, html: html) or {
			assert err.msg().contains('unknown reference'), err.msg()
			continue
		}
		assert false, 'expected an error for ${html}'
	}
	// `it` inside filter/map is V's, not a reference
	analyze(v: greet_v, html: '<p>{{ [1, 2].filter(it > n).len }}</p>')!
}

fn test_handler_value_is_trimmed() {
	c := analyze(
		v:    counter_v
		html: '<main><button @click=" inc ">+</button></main>'
	)!
	assert c.codegen()!.source.contains('c.inc()')
}

fn test_a_signal_passed_as_mut_or_ref_stays_the_signal() {
	src := greet_src('<div><button @click="label(mut n)">a</button><i @click="label(&name)">b</i></div>')
	assert src.contains('g.label(mut g.n)') && src.contains('g.label(&g.name)')
}

// `&` before a signal is a reference only where an operand starts: in `a && b`
// and `a & b` the signal is read
fn test_a_signal_after_an_and_operator_is_read() {
	src := greet_src('<div><b @if="n > 0 && name != \'\'">a</b><i :title="n&&n">b</i><u :title="7 & n">c</u><u :title="label(n) &n">d</u></div>')
	assert src.contains("holds0 := g.n.get() > 0 && g.name.get() != ''")
	assert src.contains(':= g.n.get()&&g.n.get()\n')
	assert src.contains(':= 7 & g.n.get()\n')
	assert src.contains(':= g.label(g.n.get()) &g.n.get()\n')
	refs := greet_src('<div><i @click="label(1, &name)">b</i><i @click="label(true && &name == &n)">c</i></div>')
	assert refs.contains('g.label(1, &g.name)')
	assert refs.contains('g.label(true && &g.name == &g.n)')
}

fn test_class_binding_in_any_case_keeps_the_static_class() {
	c := analyze(
		v:    counter_v
		html: '<main class="keep" :CLASS="\'dyn\'">x</main>'
		css:  '.keep{a:1} .dyn{b:2}'
	)!
	assert c.tmpl.slots.map(it.kind.str()) == ['classes'] && c.tmpl.slots[0].name == 'keep'
	assert c.codegen()!.source.contains('.dyn[') // dynamic: not tree-shaken
}

// --- @for: rows, their scope, and the type of the items (roadmap 5) ---------------

const shop_v = '
import store { Post }
import vcsr { Signal, signal }

@[vcsr.Component]
struct Shop {
	days  [2]string = ["mon", "tue"]!
	theme Theme
mut:
	items  &Signal[[]Item] = signal([]Item{})
	tags   []string @[required] // plain
	load   fn () []string = fn () []string {
		mut tags := []string{}
		tags << "new"
		return tags
	}
	n      &Signal[int] = signal(3)
	posts  []Post
	times  []time.Time
	groups [][]string
	prices map[string]f64
	rates  Rates
	name   string
	others Others
	sales  Sales
	ring   Ring
}

struct Item {
	id    int
	label string
	sizes []Size // of another file
	note  &Signal[string]
	attrs map[string]string
}

type Rates = map[string]f64
pub type Sales = Rates
type Ring = Loop
type Loop = Ring

struct Year {
	rates Rates = Rates(map[string]f64{})
}

struct Theme {
	colors []&Color
	len    []string
}

struct Color { shades []string }

fn (mut s Shop) open(all bool) []Item { return s.items.get() }
fn (mut s Shop) hidden() ![]Item { return []Item{} }
fn (s &Shop) recent() []Item { return s.items.get()[..3] }
fn (t Theme) dark() []Color { return [] }
fn (mut s Shop) buy(id int) {}
'

fn shop_src(html string) string {
	c := analyze(v: shop_v, html: html) or { panic(err) }
	return c.codegen() or { panic(err) }.source
}

fn shop_error(html string, wants ...string) {
	mut msg := 'no error'
	if c := analyze(v: shop_v, html: html) {
		c.codegen() or { msg = err.msg() }
	} else {
		msg = err.msg()
	}
	for w in wants {
		assert msg.contains(w), '${html}: "${msg}" should mention "${w}"'
	}
}

// fn_src is the text of one function of the generated code
fn fn_src(src string, name string) string {
	return src.all_after('fn ${name}').all_before('\n}\n')
}

// a row is a template of its own, whose helpers take the row: the item and its index
// come from the row's signals, the component from the row's ctx
fn test_for_rows_read_their_item() {
	src := shop_src('<ul><li @for="(i, item) in items" :key="item.id" @click="buy(item.id)" class:odd="i % 2 == 1">{{ item.label }}</li></ul>')
	assert src.contains("html:  '<ul><!----></ul>'")
	assert src.contains("html:  '<li></li>'")
	assert src.contains('runtime.bind_list_ctx(mut ins, 0, voidptr(&s), shop_slot0_read)')
	assert fn_src(src, 'shop_slot0_read') == '(ctxp voidptr, list voidptr) {
	mut s := unsafe { &Shop(ctxp) }
	from := s.items.get()
	shop_slot0_rows(ctxp, list, from)'
	assert fn_src(src, 'shop_slot0_rows') == '(_ voidptr, list voidptr, items []Item) {
	for i := 0; i < items.len; i++ {
		mut item := items[i]
		key := item.id
		runtime.add_key(list, key)
	}
	runtime.patch_list[Item](list, items, shop_r0_view)'
	assert src.contains('fn shop_r0_slot0_evt(ctxp voidptr) {
	mut row := unsafe { &runtime.ForRow[Item](ctxp) }
	mut s := unsafe { &Shop(row.ctx) }
	mut item := row.item.get()
	s.buy(item.id)
}')
	assert src.contains('fn shop_r0_slot1_get(ctxp voidptr) bool {
	mut row := unsafe { &runtime.ForRow[Item](ctxp) }
	i := row.index.get()
	return i % 2 == 1
}')
}

// the items' type is read off the logic file, through members, calls and slices
fn test_for_names_the_type_of_the_items() {
	for source, typ in {
		'items':                             'Item'
		'items.get()':                       'Item'
		'items.filter(it.id > n)':           'Item'
		'items.sorted(a.id < b.id)[1..]':    'Item'
		'open(true)':                        'Item'
		'recent()':                          'Item'
		'theme.dark()':                      'Color'
		'tags':                              'string'
		'days':                              'string'
		'theme.colors':                      '&Color'
		'theme.colors[0].shades':            'string'
		'theme.len':                         'string'
		'0..n':                              'int'
		'n - 1 .. items.len':                'int'
		'items[0].sizes':                    'Size'
		'open(items[0].id > (1)).reverse()': 'Item'
	} {
		src := shop_src('<ul><li @for="x in ${source}">{{ x }}</li></ul>')
		assert src.contains('runtime.patch_list[${typ}](list, items, shop_r0_view)'), source
	}
	assert shop_src('<ul><li @for="x in 0..n">{{ x }}</li></ul>').contains('from := runtime.range(int(0), int(s.n.get()))\n')
	// a fixed array is not an array to V, a slice of it is; and the variable is no copy
	assert shop_src('<ul><li @for="x in days">{{ x }}</li></ul>').contains('from := unsafe { s.days[..] }\n')
	assert shop_src('<ul><li @for="x in items[1 .. n] ">x</li></ul>').contains('from := unsafe { s.items.get()[1 .. s.n.get()] }\n')
	assert shop_src('<ul><li @for="x in groups[n]">x</li></ul>').contains('from := s.groups[s.n.get()]\n')
	assert shop_src('<ul><li @for="x in open(tags[1..].len > 1)">x</li></ul>').contains('from := s.open(s.tags[1..].len > 1)\n')
}

// `_` is a name that the template does not ask for
fn test_for_with_names_that_are_not_wanted() {
	src := shop_src('<ul><li @for="(_, item) in items" :key="item.id">{{ item.label }}</li></ul>')
	assert src.contains('	for n := 0; n < items.len; n++ {
		mut item := items[n]
')
	only := shop_src('<ul><li @for="(_, _) in items" :key="name">{{ n }}</li></ul>')
	assert only.contains('	for n := 0; n < items.len; n++ {
		key := s.name
')
	assert shop_src('<ul><li @for="(i, _) in items" :key="i">x</li></ul>').contains('	for i := 0; i < items.len; i++ {
		key := i
')
}

// a file can give vcsr another name, for the types of its signals too
fn test_signals_of_a_vcsr_imported_as_another_name() {
	c := analyze(
		v:    '
import vcsr as rx

@[rx.Component]
struct Probe {
mut:
	count &rx.Signal[int]      = rx.signal(7)
	tags  &rx.Signal[[]string] = rx.signal([]string{})
}
'
		html: '<p>{{ count }}<b @for="tag in tags">{{ tag }}</b></p>'
	)!
	assert c.signal_field('count')!.typ == 'int'
	src := c.codegen()!.source
	assert src.contains('runtime.to_str(p.count.get())')
	assert src.contains('from := p.tags.get()\n') && src.contains('runtime.patch_list[string](')
}

fn test_a_type_that_only_speaks_of_a_signal_is_none() {
	c := analyze(
		v:    '
import vcsr

@[vcsr.Component]
struct Probe {
mut:
	one   &vcsr.Signal[int] = vcsr.signal(1)
	two   & vcsr.Signal[int] = vcsr.signal(2)
	three &/* c */vcsr.Signal[int] = vcsr.signal(3)
	four  &vcsr .	Signal [int] = vcsr.signal(4)
	maybe ?&vcsr.Signal[int]
	give  fn () &vcsr.Signal[int] = unsafe { nil }
	all   []&vcsr.Signal[int]
	by    map[string]&vcsr.Signal[int]
	from  chan vcsr.Signal[int]
	other vcsr.NoSignal[int]
}
'
		html: '<p>{{ one }}</p>'
	)!
	for name in ['one', 'two', 'three', 'four'] {
		assert c.signal_field(name)!.typ == 'int', name
	}
	for name in ['maybe', 'give', 'all', 'by', 'from', 'other'] {
		assert c.signal_field(name) == none, name
	}
}

// where the file does not say it, or the generated code cannot name it (it imports
// only the runtime), the type is V's to find: a type parameter
fn test_for_leaves_other_types_to_v() {
	for source in ['posts', 'times', 'name.split(",")', 'hidden() or { [] }', 'others.list',
		'items.map(it.id)', '[1, 2]', 'n == 2', 'ring'] {
		src := shop_src("<ul><li @for='x in ${source}'>{{ x }}</li></ul>")
		assert src.contains('fn shop_slot0_rows[T](_ voidptr, list voidptr, items []T) {'), source
		assert src.contains('runtime.patch_list[T](list, items, shop_r0_view[T])'), source
		assert src.contains('fn shop_r0_slot0_get[T](ctxp voidptr) string {'), source
		assert src.contains('runtime.ForRow[T](ctxp)'), source
	}
	// inside, a list of a known type names it, and one of an unknown type takes the row
	// around it, only for V to find that one's type
	src := shop_src("<ul><li @for='post in posts'><b @for='item in items'>{{ item.id }}{{ post.title }}</b><i @for='tag in post.tags'>{{ tag }}</i></li></ul>")
	assert src.contains('shop_r0_slot0_rows[T](ctxp, list, from)')
	assert src.contains('fn shop_r0_slot0_rows[T](_ voidptr, list voidptr, items []Item) {')
	assert src.contains('shop_r0_slot1_rows(ctxp, list, row, from)')
	assert src.contains('fn shop_r0_slot1_rows[T, U](_ voidptr, list voidptr, _ &runtime.ForRow[T], items []U) {')
	assert src.contains('runtime.patch_list[U](list, items, shop_r0_r1_view[T, U])')
}

// a loop variable wins over a member of the component with its name, also in the
// lists inside; what the generated code names itself keeps clear of both
fn test_for_variables_shadow_and_are_not_shadowed() {
	src := shop_src('<ul><li @for="(name, tags) in items" :key="tags.id"><p>{{ name }}{{ tags.label }}{{ n }}</p><b @for="n in tags.sizes">{{ n }}{{ name }}</b></li></ul>')
	assert src.contains('runtime.to_str(name) + runtime.to_str(tags.label) + runtime.to_str(s.n.get())')
	assert src.contains('runtime.to_str(n) + runtime.to_str(name)')
	inner := fn_src(src, 'shop_r0_r1_slot0_get')
	assert inner.contains('mut row2 := unsafe { &runtime.ForRow[Size](ctxp) }')
	assert inner.contains('mut row := unsafe { &runtime.ForRow[Item](row2.ctx) }')
	assert !inner.contains('mut s :=') // it does not use the component

	clash := shop_src('<ul><li @for="(row, s) in items" :key="s.id" @click="buy(s.id)">{{ name }}{{ row }}</li></ul>')
	assert clash.contains('mut row_ := unsafe { &runtime.ForRow[Item](ctxp) }
	mut s_ := unsafe { &Shop(row_.ctx) }
	mut s := row_.item.get()
	s_.buy(s.id)')
	assert clash.contains('return runtime.to_str(s_.name) + runtime.to_str(row)')
	for name in ['list', 'items', 'key', 'n', 'v', 'holds0', 'value0', 'from'] {
		row := '<b @if="${name}.id > 0">{{ ${name}.label }}</b><input @bind="${name}.note"><i @for="x in ${name}.sizes" :key="x">{{ x }}</i>'
		for source in ['open(true)', 'posts'] {
			names_once(shop_src('<ul><li @for="${name} in ${source}" :key="${name}.id">${row}</li></ul>'))
		}
	}
}

// names_once checks that no fn of the generated code gives a name twice, to its
// parameters and its variables: V refuses that
fn names_once(src string) {
	for f in src.split('\nfn ')[1..] {
		mut names := f.all_after('(').all_before(')').split(', ').map(it.all_before(' '))
		for line in f.split_into_lines().map(it.trim_space()) {
			if line.starts_with('for ') || line.contains(' := ') {
				names << line.trim_string_left('for ').trim_string_left('mut ').all_before(' ')
			}
		}
		names = names.filter(it != '_')
		for k, name in names {
			assert name !in names[..k], f
		}
	}
}

// a chain, a list and a two-way binding in a row take the row too
fn test_blocks_inside_a_row() {
	src := shop_src('<ul><li @for="item in items"><p @if="item.id > n">{{ item.id }}</p><p @else>{{ name }}</p><input @bind="item.note"></li></ul>')
	assert fn_src(src, 'shop_r0_slot0_pick') == '(ctxp voidptr) int {
	mut row := unsafe { &runtime.ForRow[Item](ctxp) }
	mut s := unsafe { &Shop(row.ctx) }
	mut item := row.item.get()
	holds0 := item.id > s.n.get()
	if holds0 {
		return 0
	}
	return 1'
	assert src.contains('runtime.give_value(field, item.note.get())')
	assert src.contains('item.note.set(runtime.typed(item.note.peek(), v))')
}

fn test_for_errors() {
	shop_error('<ul><li @for="type in items">x</li></ul>', '`items`', 'called `type`')
	for name in ['runtime', 'vcsr', 'main'] { // modules
		shop_error('<ul><li @for="${name} in items">x</li></ul>', 'called `${name}`')
	}
	shop_error('<ul><li @for="(match, x) in items">x</li></ul>', 'called `match`')
	for name in ['_item', 'theItem', 'Item', 'char', 'dump', 'main', 'map', 'nil', 'thread', 'uint',
		'ctxp'] {
		shop_error('<ul><li @for="${name} in items">x</li></ul>', 'called `${name}`')
	}
	if _ := analyze(
		v:    'module shop\n' + shop_v
		html: '<ul><li @for="shop in items">x</li></ul>'
	) {
		assert false, 'a variable called like the module'
	}
	shop_error('<ul><li @for="(x, x) in items">x</li></ul>', 'both called `x`')
	shop_error('<ul><li @for="(k, p) in prices">x</li></ul>', '`prices` has type map[string]f64', 'array')
	shop_error('<ul><li @for="c in name">x</li></ul>', '`name` has type string')
	shop_error('<ul><li @for="i in n">x</li></ul>', '`n` has type int', '0..n')
	shop_error('<ul><li @for="i in 5">x</li></ul>', '`5` has type int', '0..n')
	shop_error('<ul><li @for="i in 1.5">x</li></ul>', '`1.5` has type f64')
	shop_error('<ul><li @for=\'c in "abc"\'>x</li></ul>', 'has type string')
	shop_error('<ul><li @for="i in items.len - 1">x</li></ul>', '`items.len - 1` has type int')
	shop_error('<ul><li @for="i in prices.len">x</li></ul>', '`prices.len` has type int')
	shop_error('<ul><li @for="i in name.len">x</li></ul>', '`name.len` has type int')
	shop_error('<ul><li @for="i in tags.cap">x</li></ul>', '`tags.cap` has type int')
	shop_error('<ul><li @for="i in rates.len">x</li></ul>', '`rates.len` has type int')
	shop_error('<ul><li @for="r in rates">x</li></ul>', '`rates` has type Rates', 'array')
	shop_error('<ul><li @for="r in sales">x</li></ul>', '`sales` has type Sales', 'array')
	shop_error('<ul><li @for="i in items"><b @for="c in i.note">x</b></li></ul>', '`i.note` is a signal', 'i.note.get()')
	shop_error('<ul><li @for="(i, x) in items"><b @for="j in i">x</b></li></ul>', '`i` has type int')
	shop_error('<ul><li @for="i in items"><b @for="a in i.attrs">x</b></li></ul>', '`i.attrs` has type map[string]string')
	shop_error('<ul><li @for="i in 0..">x</li></ul>', '`0..` is not a range', '0..n')
	shop_error('<ul><li @for="i in ..n">x</li></ul>', '`..n` is not a range')
	for source in ['items[', 'items[0)', 'items]'] {
		shop_error('<ul><li @for="x in ${source}">x</li></ul>', '`${source}` has a bracket without its pair')
	}
	shop_error('<ul><li @for="x in nope">x</li></ul>', 'unknown reference "nope"')
	shop_error('<ul><li @for="x in dark()">x</li></ul>', 'unknown reference "dark"') // it is a method of Theme
	shop_error('<ul><li @for="x in items" :key="y.id">x</li></ul>', 'unknown reference "y"')
	shop_error('<ul><li @for="x in items" @click="sell(x.id)">x</li></ul>', 'unknown handler "sell"')
	shop_error('<ul><li @for="x in x.items">x</li></ul>', 'unknown reference "x"') // not in scope yet
	shop_error('<ul><li @for="x in items">x</li><li>{{ x }}</li></ul>', 'unknown reference "x"') // no longer
	shop_error('<ul><li @for="buy in items" @click=" buy ">x</li></ul>', '`buy`', 'not a handler') // a method too
	shop_error('<ul>' + '<li @for="x in times">'.repeat(15) + '</li>'.repeat(15) + '</ul>', 'too many @for', 'line 1, col 313')
	// they say where: the element, or the {{ }}
	for li, col in {
		'<li @for="i in n">x</li>':              3
		'<li @for="Item in items">x</li>':       3
		'<li @for="(x, x) in items">x</li>':     3
		'<li @for="x in items" :key="y">x</li>': 3
		'<li @click="nope">x</li>':              3
		'<li :title="nope">x</li>':              3
		'<li>a {{ nope }}</li>':                 9
	} {
		shop_error('<ul>\n\n\t\t${li}</ul>', ' (component Shop, line 3, col ${col} of the template)')
	}
}
