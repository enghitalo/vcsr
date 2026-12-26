// Phase 19 — child components (component/child.v, prop.v, runtime/child.v).
//
// What a tag gives the component it names, by the fields of its struct, and what vcsr
// refuses; then, on the native mock DOM, when props, events and hooks run.
// testdata/component-edges puts them together in a page, on the mock and in Chrome.
//
//   v -enable-globals test tests/phase_19_child_components_test.v
module main

import os
import vcsr { Emitter, EmitterOf, Prop, Signal, signal }
import vcsr.component { Logic }
import vcsr.runtime { SlotDesc, Template, View }

const stars_v = 'module main

import vcsr as ui
import app.store

enum Size { small large }
type Points = int

@[ui.Component]
struct Stars {
	label  string
	max    int = 5
	half   bool
	ratio  f64
	id     u8
	size   Size
	pick   ui.Prop[Size]        = ui.prop(Size.small)
	value  ui.Prop[int]         = ui.prop(3)
	name   ui.Prop[string]
	track  ui.Prop[store.Track]
	count  &ui.Signal[int]      = ui.signal(0)
	rated  ui.EmitterOf[int]
	played ui.EmitterOf[store.Track]
	closed ui.Emitter
	points Points
	level  Level
	calls  ui.Prop[chan int]
}
'

const card_v = 'module main
import vcsr
@[vcsr.Component]
struct Card {
	title string @[required]
	open  &vcsr.Signal[bool]
}
'

const tick_v = 'module main
import vcsr { Prop, Signal }
@[vcsr.Component]
struct Tick {
	cell Prop[&Signal[int]]
}
'

const page_v = 'module main

import vcsr { Emitter, EmitterOf, Prop, Signal, signal }
import app.store { Track }

type Years = int

struct Item { id int }
struct Own { ids Prop[[]int] }

@[vcsr.Component]
struct Page {
	title  string
	user   Prop[string]
	count  &Signal[int]     = signal(1)
	open   &Signal[bool]    = signal(true)
	tracks &Signal[[]Track] = signal([]Track{})
	items  &Signal[[]Item]  = signal([]Item{})
	cells  []&Signal[string]
	own    Own
	gone   Emitter
	told   EmitterOf[int]
	age    Years
	level  Level // of another file
	levels &Signal[Level] = signal(first_level)
}

fn (mut p Page) total() int { return p.count.get() }
fn (mut p Page) rate(n int) {}
fn (mut p Page) hide() {}
fn (mut p Page) best() []Track { return p.tracks.get() }
'

fn logic(v string) Logic {
	return component.read_logic(v) or { panic(err) }
}

fn page(html string) !component.Component {
	return component.analyze(
		v:          page_v
		html:       html
		components: {
			'Stars': logic(stars_v)
			'Card':  logic(card_v)
			'Tick':  logic(tick_v)
		}
	)
}

fn page_src(html string) string {
	c := page(html) or { panic(err) }
	return (c.codegen() or { panic(err) }).source
}

// fn_src is the fn `name` of generated code `src`.
fn fn_src(src string, name string) string {
	at := src.index('fn ${name}(') or { panic('no fn ${name} in:\n${src}') }
	return src[at..].all_before('\n}\n') + '\n}'
}

// --- what a tag gives ------------------------------------------------------------

fn test_a_child_is_made_with_what_the_tag_gives() {
	src := page_src('<main><Stars label="It&apos;s $5" max="3" half :value="count + 1" :count="count"
		:track="tracks[0]" @rated="rate($event)" @closed="hide" /></main>')
	assert src.contains("html:  '<main><!----></main>'")
	assert src.contains('runtime.bind_child_ctx(mut ins, 0, voidptr(&p), page_slot0_view)')
	assert fn_src(src, 'page_slot0_view') == "fn page_slot0_view(ctxp voidptr) runtime.View {
	mut p := unsafe { &Page(ctxp) }
	mut child := &Stars{
		label: 'It\\'s \\$5'
		max: 3
		half: true
		value: vcsr.prop_ctx[int](ctxp, page_slot0_prop_value)
		track: vcsr.prop_ctx[mod_app_store.Track](ctxp, page_slot0_prop_track)
		count: p.count
		rated: vcsr.emitter_of_ctx[int](ctxp, page_slot0_on_rated)
		closed: vcsr.emitter_ctx(ctxp, page_slot0_on_closed)
	}
	return child.view()
}"
	assert fn_src(src, 'page_slot0_prop_value') == 'fn page_slot0_prop_value(ctxp voidptr) int {
	mut p := unsafe { &Page(ctxp) }
	return p.count.get() + 1
}'
	assert fn_src(src, 'page_slot0_on_rated') == 'fn page_slot0_on_rated(ctxp voidptr, event int) {
	mut p := unsafe { &Page(ctxp) }
	p.rate(event)
}'
	assert fn_src(src, 'page_slot0_on_closed') == 'fn page_slot0_on_closed(ctxp voidptr) {
	mut p := unsafe { &Page(ctxp) }
	p.hide()
}'
}

fn test_a_child_that_is_given_nothing() {
	src := page_src('<main><Stars /><b>{{ title }}</b></main>')
	assert fn_src(src, 'page_slot0_view') == 'fn page_slot0_view(_ voidptr) runtime.View {
	mut child := &Stars{}
	return child.view()
}'
}

fn test_static_props_are_literals_of_the_type_of_the_field() {
	for given, want in {
		'label=""':                "label: ''"
		'label="a &amp; b"':       "label: 'a & b'"
		'name="Ana"':              "name: vcsr.prop[string]('Ana')"
		'max="-3"':                'max: -3'
		'max=" 12 "':              'max: 12'
		'id="255"':                'id: 255'
		'max="2147483647"':        'max: 2147483647'
		'max="-2147483648"':       'max: -2147483648'
		'value="7"':               'value: vcsr.prop[int](7)'
		'ratio="0.5"':             'ratio: 0.5'
		'ratio="-2"':              'ratio: -2'
		'half':                    'half: true'
		'half=""':                 'half: true'
		'half="true"':             'half: true'
		'half="false"':            'half: false'
		':half="false"':           'half: false'
		':size=".large"':          'size: .large'
		':max="title.len"':        'max: p.title.len'
		':label="\'\${title}!\'"': "label: '\${p.title}!'"
	} {
		src := fn_src(page_src('<main><Stars ${given} /></main>'), 'page_slot0_view')
		assert src.contains('\t\t${want}\n'), given
	}
}

fn test_a_prop_is_a_value_where_it_is_read_and_passed_along() {
	src := page_src('<main><b @click="rate(user.len)">{{ user }}</b><Stars :name="user" /></main>')
	assert fn_src(src, 'page_slot1_get').contains('return runtime.to_str(p.user.get())')
	assert fn_src(src, 'page_slot0_evt').contains('p.rate(p.user.get().len)')
	assert fn_src(src, 'page_slot2_prop_name').contains('return p.user.get()')
}

fn test_a_signal_is_given_itself_to_who_takes_one() {
	src := page_src('<main><Stars :count="count // of both" /><Tick :cell="count" /></main>')
	assert fn_src(src, 'page_slot0_view').contains('count: p.count\n')
	assert fn_src(src, 'page_slot1_prop_cell').contains(') &vcsr.Signal[int] {')
	assert fn_src(src, 'page_slot1_prop_cell').contains('return p.count\n')
	// a loop's variable with the name of one is not it
	page_error('<main><Stars @for="count in items" :count="count" /></main>', '`count` is a value')
	page_error('<main><Stars @for="count in cells" :count="count" /></main>', '`count` can change')
}

fn test_a_field_for_a_signal_takes_no_value() {
	for given, said in {
		':open="true"':      'true'
		':open="!open"':     '!open'
		':open="open && b"': 'open && b'
		':open="title"':     'title'
		':open="total()"':   'total()'
		':open="user"':      'user'
	} {
		page_error('<main><Card title="x" ${given.replace('b"', 'open"')} /></main>',
			'`open` of <Card> takes a signal, a &vcsr.Signal[bool], and `${said.replace(' b', ' open')}` is a value')
	}
	page_error('<main><Card title="x" :open="count" /></main>', '`open` of <Card> takes a signal, a &vcsr.Signal[bool], and `count` is a &vcsr.Signal[int]')
	page_error('<main><Card @for="count in items" title="x" :open="count" /></main>', '`count` is a value')
}

fn test_a_value_of_another_type_is_seen_in_the_template() {
	for given, want in {
		':value="title"':     '`title` has type string, and `value` of <Stars> has type int'
		':value="user"':      '`user` has type string, and `value` of <Stars> has type int'
		':value="open"':      '`open` has type bool'
		':name="total()"':    '`total()` has type int, and `name` of <Stars> has type string'
		':max="title"':       '`title` has type string, and `max` of <Stars> has type int'
		':half="title.len"':  '`title.len` has type int, and `half` of <Stars> has type bool'
		':label="\'a\'.len"': "`'a'.len` has type int"
		':label="age"':       '`age` has type Years, and `label` of <Stars> has type string'
		':points="title"':    '`title` has type string, and `points` of <Stars> has type Points'
	} {
		page_error('<main><Stars ${given} /></main>', want)
	}
	// V turns a number into a wider one, and knows the types that vcsr does not
	for given in [':points="age"', ':level="title.len"', ':value="level"', ':count="levels"',
		':ratio="title.len"', ':value="tracks[0].stars"', ':size="tracks.len"',
		':value="if open { 1 } else { 2 }"'] {
		page('<main><Stars ${given} /></main>')!
	}
}

fn test_a_loop_over_what_the_module_does_not_name() {
	// what best() returns is of another module, whatever the file calls it
	assert page_src('<main><Stars @for="t in best()" :track="t" /></main>').contains('fn page_r0_view[T](')
	page_error('<main><p @for="id in own.ids">x</p></main>', '`own.ids` is a prop, and the rows of a @for come from what it holds: own.ids.get()')
	page_error('<main><p @for="main in items">x</p></main>', 'cannot have a variable called `main`')
}

fn test_a_type_of_several_words() {
	assert page_src('<main><Stars :calls="title" /></main>').contains('vcsr.prop_ctx[chan int](')
}

fn test_a_handler_that_is_only_a_name() {
	// (V knows whether a type of another file is one for the type that is wanted)
	assert page_src('<main><Card title="a" :open="levels" /></main>').contains('open: p.levels')
	page_error('<ul><Stars @for="c in cells" :name="c" /></ul>', '`c` is a signal, and `name` of <Stars> takes what it holds: c.get()')
	page_error('<ul><li @for="c in cells">{{ c }}</li></ul>', '{{ c }}: this is a signal, and what it holds is c.get()')
	page_error('<p :title="own.ids"></p>', ':title="own.ids": this is a prop, and what it holds is own.ids.get()')
	page_error('<main><button @click="count.get">x</button></main>', '@click="count.get": this only names a method, and runs nothing: write count.get(…)')
	for given in [':max="3000000000"', ':max="-3000000000"', ':points="3000000000"'] {
		page_error('<main><Stars ${given} /></main>', '3000000000 is no ', 'of <Stars> takes')
	}
	page_error('<main><Stars @rated="rate" /></main>', '`rate` takes an argument: write what it gets, as in rate($event)')
	page_error('<main><Stars @closed="gone" /></main>', '`gone` is an event of Page, which gone.emit() sends')
	page_error('<main><b @click="told"></b></main>', '`told` is an event of Page, which told.emit($event) sends')
}

fn test_a_component_has_no_type_parameters() {
	component.read_logic('module main\nimport vcsr\n@[vcsr.Component]\nstruct Kid[T] {\n\tn T\n}') or {
		assert err.msg().starts_with('Kid has type parameters')
		return
	}
	assert false
}

fn test_a_type_that_does_not_say_of_what() {
	for typ in ['Prop', 'vcsr.Prop', '&Signal', '&vcsr.Signal', 'EmitterOf', 'Signal'] {
		component.read_logic('module main\nimport vcsr { EmitterOf, Prop, Signal }\n@[vcsr.Component]\nstruct Kid {\n\tvalue ${typ}\n}') or {
			full := 'vcsr.' + typ.trim_left('&').all_after('vcsr.')
			assert err.msg() == '`value` of Kid is a ${full} and does not say of what: ${full}[int], for one'
			continue
		}
		assert false, typ
	}
}

fn test_what_the_template_calls_a_child_does_not_change_the_code() {
	// `child`, `event` and the module's name are what the generated code would use
	src := page_src('<main><Stars @for="(event, child) in items" :value="child.id + event" @rated="rate(child.id)" /></main>')
	assert fn_src(src, 'page_r0_view').contains('mut child_ := &Stars{')
	assert fn_src(src, 'page_r0_prop_value').contains('return child.id + event\n')
	assert fn_src(src, 'page_r0_on_rated').contains('(ctxp voidptr, _ int) {')
	src2 := page_src('<main><p @for="event in items"><Stars @rated="rate($event + event.id)" /></p></main>')
	assert fn_src(src2, 'page_r0_slot0_on_rated').contains('(ctxp voidptr, event_ int) {')
	assert fn_src(src2, 'page_r0_slot0_on_rated').contains('p.rate(event_ + event.id)')
}

fn test_a_row_or_a_branch_that_is_a_child_has_its_view() {
	src := page_src('<ul><Stars @for="t in tracks" :track="t" /><Stars @if="open" /><li @else>x</li></ul>')
	assert !src.contains('__page_r0_tpl') && !src.contains('__page_r1_tpl') // no markup of their own
	assert src.contains('__page_r1e0_tpl')
	assert src.contains('fn page_r0_view[T](ctxp voidptr) runtime.View {')
	assert src.contains('track: vcsr.prop_ctx[mod_app_store.Track](ctxp, page_r0_prop_track[T])')
	assert fn_src(src, 'page_r1_view').contains('mut child := &Stars{}')
	assert fn_src(src, 'page_slot1_build').contains('0 { page_r1_view(ctxp) }')
}

fn test_a_template_that_is_another_component_has_its_view() {
	src := page_src('<Stars :name="user" />')
	assert !src.contains('_tpl')
	assert src.contains('mut ins := page_root_view(voidptr(&p)).instance()')
	assert src.contains('name: vcsr.prop_ctx[string](ctxp, page_root_prop_name)')
}

fn test_hooks_are_the_methods_with_those_names() {
	assert !page_src('<p>x</p>').contains('hooks')
	for hooks in [['on_mount'], ['on_destroy'], ['on_mount', 'on_destroy']] {
		methods := hooks.map('fn (mut p Page) ${it}() {}\n').join('')
		c := component.analyze(v: page_v + methods, html: '<p>x</p>')!
		src := c.codegen()!.source
		mut given := hooks.map('${it}: page_${it}').join(', ')
		if 'on_destroy' in hooks {
			given += ', life: life'
		}
		assert src.contains('runtime.bind_hooks_ctx(mut ins, voidptr(&p), ${given})')
		for h in hooks {
			assert fn_src(src, 'page_${h}').contains('p.${h}()')
		}
	}
	for hook in ['on_mount', 'on_destroy'] {
		c := component.analyze(v: page_v + 'fn (mut p Page) ${hook}(n int) {}', html: '<p>x</p>')!
		c.codegen() or {
			assert err.msg().contains('${hook}() of Page is called by its view'), err.msg()
			continue
		}
		assert false, hook
	}
}

fn test_a_component_that_says_goodbye_has_its_props_as_they_were_last() {
	bye := page_v + 'fn (mut p Page) on_destroy() {}'
	src := component.analyze(v: bye, html: '<p>x</p>')!.codegen()!.source
	assert src.contains('runtime.bind_hooks_ctx(mut ins, voidptr(&p), on_destroy: page_on_destroy, life: life)')
	assert src.contains('import vcsr\n')
	assert src.contains('\tlife := &vcsr.ComponentLife{}\n\tp.user.lives(life)\n')
	// a component in it may ask for them too, by an event
	holds := page_src('<main><Tick :cell="count" /></main>')
	assert holds.contains('\tp.user.lives(life)\n')
	assert holds.contains('runtime.bind_hooks_ctx(mut ins, voidptr(&p), life: life)')
	assert !page_src('<p>x</p>').contains('life') && !page_src('<p>x</p>').contains('import vcsr\n')
}

fn test_a_part_of_a_picture_or_of_a_formula_is_parsed_as_one() {
	svg := 'animate animateMotion animateTransform circle clipPath defs desc ellipse feBlend feFuncR
		filter foreignObject g image line linearGradient marker mask metadata mpath path pattern polygon
		polyline radialGradient rect set stop switch symbol text textPath tspan use view'.fields()
	math := 'annotation annotation-xml maction menclose merror mfrac mi mmultiscripts mn mo mover
		mpadded mphantom mprescripts mroot mrow ms mspace msqrt mstyle msub msubsup msup mtable mtd mtext
		mtr munder munderover semantics'.fields()
	html := 'svg math feed-item fe-item a title p footer fieldset main map mark menu meter section'.fields()
	for wrap, tags in {
		'svg':  svg
		'math': math
		'':     html
	} {
		for tag in tags {
			src := page_src('<${tag} :id="title"></${tag}>')
			assert src.contains(if wrap == '' { 'wrap:' } else { "wrap:  '${wrap}'" }) == (wrap != ''), tag
		}
	}
}

fn test_the_styles_of_a_component_that_is_another_one() {
	styled := component.analyze(
		v:          page_v
		html:       '<Tick :cell="count" />'
		css:        ':root { --gap: 3px }'
		components: {
			'Tick': logic(tick_v)
		}
	)!.codegen()!.source
	assert styled.contains('runtime.add_style(p.style())')
	assert !page_src('<Tick :cell="count" />').contains('add_style')
}

// --- modules ------------------------------------------------------------------------

fn imports_of(src string) []string {
	return src.split_into_lines().filter(it.starts_with('import '))
}

fn test_the_generated_file_imports_what_the_props_take() {
	no_props := component.analyze(
		v:          page_v.replace('user   Prop[string]', 'user   string')
		html:       '<main><Stars label="x" /></main>'
		components: {
			'Stars': logic(stars_v)
		}
	)!.codegen()!.source
	assert imports_of(no_props) == ['import vcsr.runtime']
	assert imports_of(page_src('<main><Stars @closed="hide" /></main>')) == [
		'import vcsr',
		'import vcsr.runtime',
	]
	// also in a row of a row, in an @else, and for an event
	for html in [
		'<main><p @for="i in 0..2"><Stars @for="t in tracks" :track="t" /></p></main>',
		'<main><p @if="open">x</p><Stars @else @played="hide()" /></main>',
		'<main><Stars :track="tracks[0]" /><Stars @played="hide()" /></main>',
	] {
		assert imports_of(page_src(html)) == [
			'import app.store as mod_app_store',
			'import vcsr',
			'import vcsr.runtime',
		], html
	}
}

fn test_types_are_named_in_full_whatever_the_file_calls_them() {
	for imports, typ in {
		'import vcsr\nimport app.store':                    'vcsr.Prop[store.Track]'
		'import vcsr as v\nimport app.store as s':          'v.Prop[s.Track]'
		'import vcsr { Prop }\nimport app.store { Track }': 'Prop[Track]'
		'import libs.vcsr\nimport app.store':               'vcsr.Prop[store.Track]'
	} {
		l := logic('module main\n${imports}\nstruct A {\n\ttrack ${typ}\n}\n@[component]\nstruct B {\n\ttrack ${typ}\n\tall &${typ.replace('Prop[', 'Signal[[]')}\n}\n'.replace('&Signal',
			'&vcsr.Signal'))
		f := l.field('track') or { panic('no field') }
		assert '${f}'.contains("typ: 'app.store.Track'"), imports
		assert '${f}'.contains('kind: prop'), imports
	}
	// a type of the file itself, and one that only sounds like vcsr's
	l := logic('module main\nimport vcsr\nstruct Prop[T] {}\n@[vcsr.Component]\nstruct B {\n\tx Prop[int]\n}')
	assert '${l.field('x') or { panic('no field') }}'.contains('kind: plain')
}

fn test_a_component_is_of_the_module_of_its_files() {
	src := component.analyze(
		v:    '@[has_globals]\nmodule shop\nimport vcsr\n@[vcsr.Component]\nstruct Sale { n int }'
		html: '<p>{{ n }}</p>'
	)!.codegen()!.source
	assert src.contains('\nmodule shop\n')
	// V gives no variable the name of the module, and the receiver of Sale would be `s`
	one := component.analyze(
		v:    'module s\nimport vcsr\n@[vcsr.Component]\nstruct Sale { n int }'
		html: '<p>{{ n }}</p>'
	)!.codegen()!.source
	assert one.contains('fn (mut s_ Sale) view()') && one.contains('return runtime.to_str(s_.n)')
}

// --- what vcsr refuses --------------------------------------------------------------

fn page_error(html string, wants ...string) {
	c := page(html) or {
		for want in wants {
			assert err.msg().contains(want), '${html}: ${err.msg()}'
		}
		return
	}
	c.codegen() or {
		for want in wants {
			assert err.msg().contains(want), '${html}: ${err.msg()}'
		}
		return
	}
	assert false, 'expected an error for ${html}'
}

fn test_the_tag_names_a_component_and_its_fields() {
	page_error('<main>\n  <Star /></main>', 'there is no component Star beside Page', 'component Page, line 2, col 3 of the template')
	page_error('<main><Stars titel="x" /></main>', '<Stars> has no `titel`, but label, max, half',
		'@rated, @played, @closed', 'line 1, col 7')
	page_error('<main><Stars @click="hide" /></main>', '<Stars> has no `click`, but label')
	page_error('<main><Stars class="big" /></main>', '<Stars> has no `class`')
	page_error('<main><Stars label="a" :label="title" /></main>', 'label')
	page_error('<main><Stars rated="x" /></main>', '`rated` of <Stars> is an event: write @rated="…"')
	page_error('<main><Stars :rated="count" /></main>', '`rated` of <Stars> is an event: write @rated="…"')
	page_error('<main><Stars @value="hide" /></main>', '`value` of <Stars> is not an event: write :value="…"')
	page_error('<main><Stars :value="cuont" /></main>', 'unknown reference "cuont"')
	page_error('<main><Stars @closed="hyde" /></main>', 'unknown handler "hyde"')
}

fn test_a_static_prop_is_a_value_of_the_type() {
	for prop, typ in {
		'max="many"':                 'int'
		'max="1.5"':                  'int'
		'max=""':                     'int'
		'max="3px"':                  'int'
		'max="- 3"':                  'int'
		'id="-1"':                    'u8'
		'id="256"':                   'u8'
		'max="2147483648"':           'int'
		'max="-2147483649"':          'int'
		'max="99999999999999999999"': 'int'
		'value="3000000000"':         'int'
		'value="x"':                  'int' // not a vcsr.Prop[int]: that is how it is given
		'half="yes"':                 'bool'
		'ratio="1,5"':                'f64'
		'size="large"':               'Size'
		'pick="large"':               'Size'
		'count="3"':                  '&vcsr.Signal[int]'
		'track="x"':                  'app.store.Track'
	} {
		name := prop.all_before('=')
		page_error('<main><Stars ${prop} /></main>',
			'${prop.all_after('=')} is no ${typ}, which `${name}` of <Stars> takes. An expression goes in :${name}="…"')
	}
}

fn test_a_field_that_is_given_once_does_not_change() {
	for expr, name in {
		'count':                'count'
		'count + 1':            'count'
		'total':                'total'
		'title.len + total()':  'total'
		'user.len':             'user'
		'if open { 1 } else 2': 'open'
	} {
		page_error('<main><Stars :max="${expr}" /></main>', '`max` of <Stars> is given once, and `${name}` can change: make it a vcsr.Prop[int]')
	}
	page_error('<main><Stars @for="i in 0..3" :max="i" /></main>', '`i` can change')
	page_error('<main><Stars @for="(i, t) in items" :max="t.id" /></main>', '`t` can change')
	page_error('<main><Stars @for="title in items" :max="title.id" /></main>', '`title` can change')
}

fn test_fields_that_have_to_be_given() {
	page_error('<main><Card :open="open" /></main>', '<Card> needs `title`')
	page_error('<main><Card title="x" /></main>', '<Card> needs `open`')
	assert page_src('<main><Card title="x" :open="open" /></main>').contains('open: p.open')
	page_error('<main><Tick /></main>', '<Tick> needs `cell`') // there is no signal to start with
}

fn test_events_of_a_component_are_not_those_of_the_browser() {
	page_error('<main><Stars @closed="rate($event)" /></main>', '@closed of <Stars> brings no value, so it has no $event')
	for mod in ['stop', 'enter', 'prevent'] {
		page_error('<main><Stars @rated.${mod}="rate($event)" /></main>', '@rated.${mod} on <Stars> at line 1, col 14',
			'modifiers are for the events of the browser, and <Stars> is a component')
	}
}

fn test_what_only_an_element_takes() {
	page_error('<main><Stars @bind="count" /></main>', '@bind and class:name are for HTML elements, and <Stars> is a component')
	page_error('<main><Stars class:big="open" /></main>', '@bind and class:name are for HTML elements')
	page_error('<main><Stars>five</Stars></main>', '<Stars> is given content')
	page_error('<main><Stars><b>x</b></Stars></main>', '<Stars> is given content')
	assert page_src('<main><Stars>\n <!-- none -->\n</Stars></main>').contains('&Stars{}')
}

fn test_a_component_does_not_write_its_props() {
	page_error('<main><input @bind="user"></main>', '@bind="user": a component does not write its props',
		'vcsr.Signal', 'line 1, col 7')
	// a loop's variable with the name of one is not it
	assert page_src('<main><p @for="user in cells"><input @bind="user"></p></main>').contains('user.set(')
}

fn nesting_error(templates map[string]string) string {
	mut known := map[string]Logic{}
	for name, _ in templates {
		known[name] = logic('module main\nimport vcsr\n@[vcsr.Component]\nstruct ${name} { n int }')
	}
	mut comps := []component.Component{}
	for name, html in templates {
		comps << component.analyze(
			v:          'module main\nimport vcsr\n@[vcsr.Component]\nstruct ${name} { n int }'
			html:       html
			components: known
		) or { panic(err) }
	}
	component.check_nesting(comps) or { return err.msg() }
	return ''
}

fn test_a_component_that_always_holds_itself_never_ends() {
	assert nesting_error({
		'Ant': '<p><Ant /></p>'
	}) == '<Ant> holds <Ant>, and so on without end: put one of them under an @if or a @for (component Ant, line 1, col 4 of the template)'
	assert nesting_error({
		'Ant': '<p><Bee /></p>'
		'Bee': '<Cat />'
		'Cat': '<p><b>x</b><Bee /></p>'
	}) == '<Bee> holds <Cat> holds <Bee>, and so on without end: put one of them under an @if or a @for (component Cat, line 1, col 12 of the template)'
	assert nesting_error({
		'Ant': '<p>{{ n }}<Ant @if="n > 1" /></p>'
	}) == ''
	assert nesting_error({
		'Ant': '<p><Bee /><Bee /></p>'
		'Bee': '<p><Ant @if="n > 1" /><b @for="i in 0..n"><Ant /></b></p>'
	}) == ''
}

fn test_the_command_knows_the_components_beside_a_file_and_refuses_a_circle() {
	dir := os.join_path(os.vtmp_dir(), 'vcsr_phase_19_${os.getpid()}')
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	vcsr_exe := os.join_path(dir, 'vcsr')
	built := os.exec([@VEXE, '-enable-globals', '-o', vcsr_exe,
		os.join_path(@DIR, '..', 'cmd', 'vcsr')])
	assert built.exit_code == 0, built.output
	for name, html in {
		'ant': '<p><Bee n="1" /></p>'
		'bee': '<p><Ant n="1" /></p>'
	} {
		os.write_file(os.join_path(dir, '${name}.html'), html)!
		os.write_file(os.join_path(dir, '${name}.v'), 'module main\nimport vcsr\n@[vcsr.Component]\nstruct ${name.capitalize()} {\n\tn int\n}\n')!
	}
	for what in [dir, os.join_path(dir, 'ant')] {
		run := os.exec([vcsr_exe, 'gen', what])
		assert run.exit_code != 0 && run.output.contains('<Ant> holds <Bee> holds <Ant>, and so on without end'), run.output
		assert !os.exists(os.join_path(dir, 'ant.gen.v'))
	}
	os.write_file(os.join_path(dir, 'bee.html'), '<b>{{ n }}</b>')!
	one := os.exec([vcsr_exe, 'gen', os.join_path(dir, 'ant')])
	assert one.exit_code == 0, one.output
	assert os.exists(os.join_path(dir, 'ant.gen.v')) && !os.exists(os.join_path(dir, 'bee.gen.v'))
	// what is wrong with another one is told only if the one that is asked for needs it
	os.write_file(os.join_path(dir, 'bee.v'), 'module main\n')!
	missing := os.exec([vcsr_exe, 'gen', os.join_path(dir, 'ant')])
	assert missing.exit_code != 0 && missing.output.contains('there is no component Bee beside Ant'), missing.output
	assert missing.output.contains('bee: no @[vcsr.Component] struct found in logic file')
	os.write_file(os.join_path(dir, 'ant.html'), '<p>{{ nope }}</p>')!
	own := os.exec([vcsr_exe, 'gen', os.join_path(dir, 'ant')])
	assert own.output.contains('unknown reference "nope"') && !own.output.contains('bee:'), own.output
	os.write_file(os.join_path(dir, 'ant.html'), '<p>{{ n }}</p>')!
	alone := os.exec([vcsr_exe, 'gen', os.join_path(dir, 'ant')])
	assert alone.exit_code == 0, alone.output
	assert os.exec([vcsr_exe, 'gen', dir]).exit_code != 0
	none_there := os.exec([vcsr_exe, 'gen', os.join_path(dir, 'cow')])
	assert none_there.exit_code != 0 && none_there.output.contains('there is no component ${dir}/cow: it is a'), none_there.output
	bad := os.exec([vcsr_exe, 'gen', os.join_path(dir, 'bee')])
	assert bad.exit_code != 0 && bad.output.count('bee: no @[vcsr.Component]') == 1, bad.output
	os.write_file(os.join_path(dir, 'bee.v'), 'module main\nimport vcsr\n@[vcsr.Component]\nstruct Bee {}\n')!
	os.write_file(os.join_path(dir, 'bee.html'), '<b>{{ nothing }}</b>')!
	assert os.exec([vcsr_exe, 'gen', os.join_path(dir, 'ant')]).exit_code == 0
}

fn test_a_component_with_the_name_of_an_html_element() {
	h1 := 'module main\nimport vcsr\n@[vcsr.Component]\nstruct H1 { n int }'
	component.analyze(v: h1, html: '<main>\n<H1 /></main>') or {
		assert err.msg() == '<H1> is HTML, in capitals too, so the component H1 needs another name (component H1, line 2, col 1 of the template)'
		return
	}
	assert false, 'expected an error'
}

fn test_a_compile_time_builtin_in_a_prop_is_seen() {
	assert page('<main><Stars :name="title" /></main>')!.codegen()!.compiles_with_stock_v
	for given in [':name="$if x64 { user } $else { title }"', '@closed="$if x64 { hide() }"'] {
		c := component.analyze(
			v:          page_v.replace('open  ', 'x64  ')
			html:       '<main><Stars ${given} /></main>'
			components: {
				'Stars': logic(stars_v)
			}
		)!
		assert !c.codegen()!.compiles_with_stock_v, given
	}
}

// --- props and events at run time ----------------------------------------------------

@[heap]
struct Log {
mut:
	lines []string
	n     &Signal[int] = signal(1)
	other &Signal[int] = signal(5)
	seen  Prop[int]
	dom   View
	// a component given `:name="items[0]"`, where the page shows it while there are any
	items &Signal[[]string] = signal(['a'])
	name  Prop[string]
	life  &vcsr.ComponentLife = &vcsr.ComponentLife{}
}

fn (mut l Log) take() string {
	said := l.lines.join(' ')
	l.lines.clear()
	return said
}

fn log_double(ctx voidptr) int {
	mut l := unsafe { &Log(ctx) }
	return l.n.get() * 2
}

fn log_reads(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.lines << l.seen.get().str()
}

fn log_peeks(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.lines << l.seen.peek().str()
}

fn test_a_prop_follows_what_it_is_given() {
	mut l := &Log{}
	l.seen = vcsr.prop_ctx[int](voidptr(l), log_double)
	mut reads := vcsr.effect_handle_ctx(log_reads, voidptr(l))
	assert l.take() == '2'
	l.n.set(4)
	assert l.take() == '8' && l.seen.get() == 8
	reads.dispose()
	vcsr.effect_ctx(log_peeks, voidptr(l))
	assert l.take() == '8'
	l.n.set(5)
	assert l.take() == '' && l.seen.peek() == 10
	assert vcsr.prop('x').get() == 'x' && vcsr.prop(7).peek() == 7
	assert Prop[string]{}.get() == '' // a field that is not given
}

fn log_hears(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.lines << 'heard ${l.other.get()}'
}

fn log_hears_value(ctx voidptr, v string) {
	mut l := unsafe { &Log(ctx) }
	l.lines << '${v} ${l.other.get()}'
}

fn log_tells(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.n.get()
	vcsr.emitter_ctx(ctx, log_hears).emit()
	vcsr.emitter_of_ctx[string](ctx, log_hears_value).emit('it')
}

fn test_an_event_runs_the_handler_and_the_one_who_tells_does_not_follow_what_it_reads() {
	Emitter{}.emit() // nobody listens
	EmitterOf[int]{}.emit(3)
	mut l := &Log{}
	vcsr.effect_ctx(log_tells, voidptr(l))
	assert l.take() == 'heard 5 it 5'
	l.other.set(6)
	assert l.take() == ''
	l.n.set(2)
	assert l.take() == 'heard 6 it 6'
}

// --- after the effects ---------------------------------------------------------------

fn log_after(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.lines << 'after ${l.n.peek()}'
	if l.n.peek() < 3 {
		vcsr.after_flush(log_after, ctx)
		l.n.set(l.n.peek() + 1)
	}
}

fn log_waits(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.lines << 'effect ${l.n.get()}'
	if l.n.peek() == 1 {
		vcsr.after_flush(log_after, ctx)
	}
}

fn log_second(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.lines << 'second ${l.n.get()}'
}

fn test_what_waits_for_the_effects_runs_when_all_have_run() {
	mut l := &Log{}
	l.n.set(3)
	vcsr.after_flush(log_after, voidptr(l))
	assert l.take() == 'after 3' // there is nothing to wait for
	vcsr.effect_ctx(log_waits, voidptr(l))
	vcsr.effect_ctx(log_second, voidptr(l))
	l.take()
	l.n.set(1)
	assert l.take() == 'effect 1 second 1 after 1 effect 2 second 2 after 2 effect 3 second 3 after 3'
}

fn count_after(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.n.set(l.n.peek() + 1)
}

fn count_for_ever(ctx voidptr) {
	count_after(ctx)
	vcsr.after_flush(count_for_ever, ctx)
}

fn test_what_brings_more_of_the_same_each_time_stops() {
	mut l := &Log{}
	l.n.set(0)
	vcsr.after_flush(count_for_ever, voidptr(l))
	assert l.n.get() == 1000
	vcsr.change_begin()
	for _ in 0 .. 5000 { // a long list is no such thing: they all come at once
		vcsr.after_flush(count_after, voidptr(l))
	}
	vcsr.change_end()
	assert l.n.get() == 6000
}

// what is written in a change of several steps is there at once, and its effects run when
// the change is over
fn test_effects_wait_for_the_end_of_a_change() {
	mut l := &Log{}
	vcsr.effect_ctx(log_second, voidptr(l))
	l.take()
	vcsr.change_begin()
	l.n.set(7)
	vcsr.change_begin()
	l.n.set(8)
	vcsr.after_flush(log_after, voidptr(l))
	vcsr.change_end()
	assert l.take() == '' && l.n.get() == 8
	vcsr.change_end()
	assert l.take() == 'second 8 after 8'
}

// --- hooks -----------------------------------------------------------------------------

// Probe is a component as vcsr writes them, `<i>{{ name }}</i>`, that says when its hooks
// run and what the page shows then.
@[heap]
struct Probe {
	name string
	on   &Board = unsafe { nil }
mut:
	hide bool // its on_mount() closes the board
}

const probe_tpl = Template{
	html:  '<i></i>'
	slots: [SlotDesc{
		kind: .text
	}]
}

fn probe_name(ctx voidptr) string {
	p := unsafe { &Probe(ctx) }
	return p.name
}

fn probe_mounted(ctx voidptr) {
	mut p := unsafe { &Probe(ctx) }
	mut b := unsafe { p.on }
	b.lines << '+${p.name}[${b.shows()}]'
	b.other.get() // an effect that shows it does not follow this
	if p.hide {
		b.shown.set(-1)
	}
}

fn probe_leaves(ctx voidptr) {
	mut p := unsafe { &Probe(ctx) }
	mut b := unsafe { p.on }
	b.lines << '-${p.name}[${b.shows()}]'
	b.other.get()
}

fn (p &Probe) view() View {
	mut ins := probe_tpl.instance()
	runtime.bind_text_ctx(mut ins, 0, voidptr(p), probe_name)
	runtime.bind_hooks_ctx(mut ins, voidptr(p), on_mount: probe_mounted, on_destroy: probe_leaves)
	return ins.view()
}

// Board is a component with hooks too. It holds two of them, and another two, or one that
// is all there is to the branch, by what it shows.
@[heap]
struct Board {
mut:
	dom   View
	lines []string
	hide  bool // see Probe
	shown &Signal[int] = signal(-1)
	other &Signal[int] = signal(0)
}

const board_tpl = Template{
	html:  '<p><!----><!----><!----></p>'
	slots: [SlotDesc{
		kind:   .child
		anchor: 0
	}, SlotDesc{
		kind:   .cond
		anchor: 1
	}, SlotDesc{
		kind:   .child
		anchor: 2
	}]
}

const pair_tpl = Template{
	html:  '<b><!----><!----></b>'
	slots: [SlotDesc{
		kind:   .child
		anchor: 0
	}, SlotDesc{
		kind:   .child
		anchor: 1
	}]
}

fn (b &Board) shows() string {
	return if b.dom.root == unsafe { nil } { '' } else { b.dom.text('p') }
}

fn (mut b Board) take() string {
	said := b.lines.join(' ')
	b.lines.clear()
	return said
}

fn probe_on(ctx voidptr, name string) View {
	b := unsafe { &Board(ctx) }
	return (&Probe{
		name: name
		on:   b
		hide: b.hide && name == 'b'
	}).view()
}

fn board_a(ctx voidptr) View {
	return probe_on(ctx, 'a')
}

fn board_b(ctx voidptr) View {
	return probe_on(ctx, 'b')
}

fn board_c(ctx voidptr) View {
	return probe_on(ctx, 'c')
}

fn board_z(ctx voidptr) View {
	return probe_on(ctx, 'z')
}

fn board_pick(ctx voidptr) int {
	mut b := unsafe { &Board(ctx) }
	return b.shown.get()
}

fn board_branch(ctx voidptr, branch int) View {
	if branch == 1 {
		return probe_on(ctx, 'd')
	}
	mut ins := pair_tpl.instance()
	runtime.bind_child_ctx(mut ins, 0, ctx, board_b)
	runtime.bind_child_ctx(mut ins, 1, ctx, board_c)
	return ins.view()
}

fn board_mounted(ctx voidptr) {
	mut b := unsafe { &Board(ctx) }
	b.lines << '+board'
}

fn board_leaves(ctx voidptr) {
	mut b := unsafe { &Board(ctx) }
	b.lines << '-board'
}

fn (mut b Board) view() View {
	mut ins := board_tpl.instance()
	runtime.bind_child_ctx(mut ins, 0, voidptr(b), board_a)
	runtime.bind_if_ctx(mut ins, 1, voidptr(b), board_pick, board_branch)
	runtime.bind_child_ctx(mut ins, 2, voidptr(b), board_z)
	runtime.bind_hooks_ctx(mut ins, voidptr(b), on_mount: board_mounted, on_destroy: board_leaves)
	b.dom = ins.view()
	return b.dom
}

fn test_hooks_run_when_the_view_is_on_the_page() {
	mut b := &Board{}
	mut dom := b.view()
	assert b.take() == '' // it is not there yet
	runtime.mount_view(dom, '#app')
	assert b.take() == '+a[az] +z[az] +board' // those it holds first
	b.shown.set(0)
	assert b.take() == '+b[abcz] +c[abcz]' // when all of what changed shows
	b.shown.set(1)
	assert b.take() == '-b[abcz] -c[abcz] +d[adz]' // while it still does
	b.shown.set(-1)
	assert b.take() == '-d[adz]'
	assert b.other.subscriber_count() == 0 // what a hook reads, the @if does not follow
	dom.dispose()
	assert b.take() == '-board -a[az] -z[az]' // and the other way round
	dom.dispose()
	assert b.take() == ''
}

fn test_a_view_that_never_got_on_the_page_runs_none() {
	mut b := &Board{}
	mut dom := b.view()
	b.shown.set(0)
	dom.dispose()
	assert b.take() == ''
}

fn test_who_leaves_before_its_on_mount_runs_neither() {
	mut b := &Board{
		hide: true
	}
	runtime.mount_view(b.view(), '#app')
	b.take()
	b.shown.set(0)
	assert b.take() == '+b[abcz] -b[abcz]' // b closes the board, and c was next
	assert b.dom.html() == '<p><i>a</i><!----><!----><i>z</i><!----></p>'
}

fn test_a_view_that_two_components_share_runs_the_hooks_of_both() {
	b := &Board{}
	inner := Probe{
		name: 'inner'
		on:   b
	}
	outer := &Probe{
		name: 'outer'
		on:   b
	}
	mut ins := inner.view().instance()
	runtime.bind_hooks_ctx(mut ins, voidptr(outer),
		on_mount:   probe_mounted
		on_destroy: probe_leaves
	)
	mut dom := ins.view()
	assert dom.html() == '<i>inner</i>'
	runtime.mount_view(dom, '#app')
	dom.dispose()
	assert b.lines == ['+inner[]', '+outer[]', '-outer[]', '-inner[]']
}

fn (b Board) style() string {
	return ''
}

fn test_an_app_runs_the_hooks_of_its_root() {
	mut one, mut two := &Board{}, &Board{}
	mut app := runtime.new_app(root: '#app')
	app.render(mut one)
	assert one.take() == ''
	app.mount()
	assert one.take() == '+a[az] +z[az] +board'
	app.mount()
	assert one.take() == ''
	app.render(mut two) // another page
	assert one.take() == '-board -a[az] -z[az]' && two.take() == '+a[az] +z[az] +board'
	app.unmount()
	assert two.take() == '-board -a[az] -z[az]'
}

// --- a view whose hooks do more ---------------------------------------------------------

fn log_view(l &Log, hooks runtime.Hooks) View {
	mut ins := Template{
		html: '<i></i>'
	}.instance()
	runtime.bind_hooks_ctx(mut ins, voidptr(l), hooks)
	return ins.view()
}

fn log_first(ctx voidptr) string {
	l := unsafe { &Log(ctx) }
	return l.items.get()[0]
}

fn log_len(ctx voidptr) int {
	l := unsafe { &Log(ctx) }
	return l.items.get().len
}

fn log_says(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.lines << l.name.get()
}

fn log_if_any(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	if l.items.get().len == 0 {
		l.items.set(['', '']) // what comes of the change is a part of it
		l.dom.dispose()
	}
}

// named_log is on the page while there are items, and says its name as it leaves.
fn named_log() &Log {
	mut l := &Log{}
	l.name = vcsr.prop_ctx[string](voidptr(l), log_first)
	l.name.lives(l.life)
	l.dom = log_view(l, on_destroy: log_says, life: l.life)
	vcsr.view_effect_ctx(log_if_any, voidptr(l))
	runtime.mount_view(l.dom, '#app')
	return l
}

fn test_on_destroy_finds_a_prop_as_it_was_before_the_change() {
	mut l := named_log()
	l.items.set([]) // nobody has read the prop
	assert l.take() == 'a'
	l = named_log()
	assert l.name.get() == 'a' // a handler did, a while ago
	l.items.set(['b'])
	l.items.set([])
	assert l.take() == 'b'
	assert l.name.get() == '' // it left, and the change is over
	l = named_log()
	l.items.set(['c'])
	l.dom.dispose() // by no write at all
	assert l.take() == 'c'
}

fn log_empties(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.items.set([])
	l.lines << l.seen.get().str() + l.items.get().len.str()
	l.n.set(8)
}

fn log_n(ctx voidptr) int {
	l := unsafe { &Log(ctx) }
	return l.n.get()
}

// what an on_destroy() writes is a part of the change too: the next one still finds its props,
// and one of a component that stays is what it is now
fn test_a_prop_is_as_before_also_after_what_another_on_destroy_writes() {
	mut l := &Log{}
	l.name = vcsr.prop_ctx[string](voidptr(l), log_first)
	l.name.lives(l.life)
	l.seen = vcsr.prop_ctx[int](voidptr(l), log_len)
	l.seen.lives(&vcsr.ComponentLife{})
	mut ins := log_view(l, on_destroy: log_says, life: l.life).instance()
	runtime.bind_hooks_ctx(mut ins, voidptr(l), on_destroy: log_empties)
	l.dom = ins.view()
	runtime.mount_view(l.dom, '#app')
	l.dom.dispose()
	assert l.take() == '00 a'
	mut fixed := vcsr.prop(3)
	fixed.lives(l.life)
	assert fixed.get() == 3
}

fn log_first_effect(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	if l.n.get() == 1 {
		l.items.set(['b'])
		l.dom.dispose()
	}
}

// the first run of an effect is a change like any other
fn test_a_prop_is_as_before_the_first_run_of_an_effect() {
	mut l := named_log()
	l.items.set(['x'])
	vcsr.effect_ctx(log_first_effect, voidptr(l))
	assert l.take() == 'x'
}

fn log_writes_in_a_prop(ctx voidptr) string {
	mut l := unsafe { &Log(ctx) }
	vcsr.effect_ctx(log_hears_items, ctx)
	return l.items.get()[0]
}

// only the expression is read as before, and no effect that runs meanwhile
fn test_an_effect_never_reads_what_was_before() {
	mut l := &Log{}
	l.name = vcsr.prop_ctx[string](voidptr(l), log_writes_in_a_prop)
	l.name.lives(l.life)
	l.dom = log_view(l, on_destroy: log_says, life: l.life)
	runtime.mount_view(l.dom, '#app')
	vcsr.change_begin()
	l.items.set(['b'])
	l.dom.dispose()
	vcsr.change_end()
	assert l.take() == 'b a'
}

fn log_empties_items(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.items.set([])
}

fn log_fills_items(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.items.set(['saved'])
}

// a view leaves by no write, and what it writes puts another one on the page, which writes
// as it gets there and so leaves again: each of these is a change of its own
fn test_what_on_destroy_writes_is_on_the_page_before_the_next_change() {
	mut l := &Log{}
	l.name = vcsr.prop_ctx[string](voidptr(l), log_first)
	l.name.lives(l.life)
	l.dom = log_view(l, on_mount: log_empties_items, on_destroy: log_says, life: l.life)
	vcsr.view_effect_ctx(log_shows_items, voidptr(l))
	editor := log_view(l, on_destroy: log_fills_items)
	runtime.mount_view(editor, '#app')
	assert l.take() == ''
	mut e := editor
	e.dispose()
	assert l.take() == 'on saved'
}

fn log_shows_items(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	if l.items.get() == ['saved'] {
		l.lines << 'on'
		runtime.mount_view(l.dom, '#app')
	} else if l.items.get().len == 0 {
		l.dom.dispose()
	}
}

// an effect that the app has not disposed goes on, and reads what is now
fn test_a_prop_of_a_component_that_left_is_what_it_is_now() {
	mut l := named_log()
	l.items.set([])
	assert l.take() == 'a'
	mut left := vcsr.effect_handle_ctx(log_name_if_any, voidptr(l))
	l.take()
	l.items.set(['b'])
	l.items.set(['c'])
	left.dispose()
	assert l.take() == 'b c'
}

fn log_name_if_any(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	if l.items.get().len > 0 {
		l.lines << l.name.get()
	}
}

fn log_hears_items(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.other.get()
	l.lines << l.items.get()[0]
}

fn log_hides(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	vcsr.effect_ctx(log_shown, ctx)
	l.lines.clear()
	l.other.set(0)
}

fn log_shown(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.lines << 'shown ${l.other.get()}'
}

fn log_if(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	if l.other.get() == 0 {
		l.dom.dispose()
	}
}

fn test_an_effect_of_a_view_that_leaves_by_what_its_on_mount_writes_does_not_run_again() {
	mut l := &Log{}
	l.dom = log_view(l, on_mount: log_hides)
	vcsr.view_effect_ctx(log_if, voidptr(l)) // the @if around it
	runtime.mount_view(l.dom, '#app')
	assert l.take() == ''
	assert l.other.subscriber_count() == 1
}

fn log_leaves_at_once(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	vcsr.effect_ctx(log_hears, ctx)
	l.dom.dispose()
	vcsr.effect_ctx(log_second, ctx)
}

fn test_a_view_that_leaves_in_its_on_mount_takes_the_effects_of_that_along() {
	mut l := &Log{}
	l.dom = log_view(l, on_mount: log_leaves_at_once)
	runtime.mount_view(l.dom, '#app')
	assert l.take() == 'heard 5 second 1'
	assert l.other.subscriber_count() == 0 && l.n.subscriber_count() == 0
}

fn log_nothing(ctx voidptr) {}

fn test_an_effect_that_is_made_later_is_not_of_the_view() {
	mut l := &Log{}
	mut dom := log_view(l, on_mount: log_nothing)
	runtime.mount_view(dom, '#app')
	vcsr.effect_ctx(log_second, voidptr(l))
	dom.dispose()
	l.take()
	l.n.set(3)
	assert l.take() == 'second 3'
}

fn log_goes(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.items.set([])
}

// the inner one of two components with one view is on the page first, and may take both away
fn test_a_prop_is_as_before_for_a_component_that_was_not_on_the_page_yet() {
	mut l := &Log{}
	l.name = vcsr.prop_ctx[string](voidptr(l), log_first)
	l.name.lives(l.life)
	mut ins := log_view(l, on_mount: log_goes, on_destroy: log_says).instance()
	runtime.bind_hooks_ctx(mut ins, voidptr(l), life: l.life)
	l.dom = ins.view()
	vcsr.view_effect_ctx(log_if_any, voidptr(l))
	runtime.mount_view(l.dom, '#app')
	assert l.take() == 'a'
}

fn log_makes_one(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	if l.other.get() == 9 {
		vcsr.effect_ctx(log_second, ctx)
	}
}

fn log_writes(ctx voidptr) {
	mut l := unsafe { &Log(ctx) }
	l.other.set(9)
}

fn test_an_effect_that_another_one_makes_is_not_of_the_view_that_wrote() {
	mut l := &Log{}
	vcsr.effect_ctx(log_makes_one, voidptr(l))
	mut dom := log_view(l, on_mount: log_writes)
	runtime.mount_view(dom, '#app')
	dom.dispose()
	l.take()
	l.n.set(3)
	assert l.take() == 'second 3'
}
