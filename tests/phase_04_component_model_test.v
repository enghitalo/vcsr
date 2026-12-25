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
		'import vcsr\n#\n@[heap; if debug ?; vcsr.Component]',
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
	for group in ["Route(path: '/', component: 'list')", 'Route(component)', "component: 'list'",
		"component('list')", 'if component ?', 'if !component ?', 'inline; if debug && component ?',
		'inline; if debug || component ?', 'inline; if (component ?) && linux',
		'inline, if linux && (component ?)'] {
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
	// a file cut short is V's to report
	for tail in ['fn (l List', "const s = 'open", "const s = r'open", 'const s = "\\', '/* open',
		'// end', '/', '@[', '@[heap'] {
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
		html: '<main><Button :label="ok" @click="noop" /></main>'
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
	assert src.contains("runtime.to_str('hi \${g.name.get()} \${g.label()}')")
	assert src.contains('runtime.to_str(int(g.n.get()) < 10)')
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
	assert src.contains('runtime.to_str(f.items.get().filter(it > 1).len)')
	assert src.contains('runtime.to_str(int(f.it))')
}

fn test_format_specifiers_are_left_alone_by_codegen() {
	// #23: `:.2f` is not a reference (and not rewritten when a field shares its letter)
	src := analyze(
		v:    '@[vcsr.Component]\nstruct Cart {\nmut:\n\tprice vcsr.Signal[f64] = signal(1.5)\n\tf int\n\tx int\n}'
		html: "<p>{{ '\${price:.2f} \${x:x}' }}</p>"
	)!.codegen()!.source
	assert src.contains("runtime.to_str('\${c.price.get():.2f} \${c.x:x}')")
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
		html: '<main><Link to="/">Home</Link><Button :label="ok" @click="noop" /><p>x</p></main>'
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
	assert bind_src.contains('g.name.set(v)')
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

fn test_for_count_is_parenthesized_and_handles_ranges() {
	range_src := greet_src('<ul><li @for="i in 0..n">{{ i }}</li></ul>')
	assert range_src.contains('return if (g.n.get()) > (0) { (g.n.get()) - (0) } else { 0 }')
	sum_src := greet_src('<ul><li @for="w in name.split(\' \') + [\'x\']">{{ w }}</li></ul>')
	assert sum_src.contains("return (g.name.get().split(' ') + ['x']).len")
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
	assert src.contains('to_str(g.n.get()&&g.n.get())')
	assert src.contains('to_str(7 & g.n.get())')
	assert src.contains('to_str(g.label(g.n.get()) &g.n.get())')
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
