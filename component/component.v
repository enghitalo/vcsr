// Phase 04 — Component model: pair the file triplet, resolve refs, EMIT PLAIN V.
//
// A component is three co-located files sharing a basename — `name.v` (logic:
// the @[vcsr.Component] struct + signal fields + handlers), `name.html` (template),
// `name.css` (styles, optional). `analyze` is what vcsr does after reading them
// off disk: it parses the logic file for the struct's name/fields/methods, the
// template (phase 01 → 02 → 03), resolves the template's references against the
// struct, and yields a `Component` IR. `codegen` then emits `name.gen.v` — plain
// V implementing `view()`/`style()` that imports only the vcsr runtime, with NO
// `$vui`/`$css`/`$`-builtins (the "no V compiler changes" rule).
//
// See ../docs/ARCHITECTURE.md and ../docs/COMPONENTS.md.
module component

import strings
import vcsr.ast
import vcsr.parser
import vcsr.slots
import vcsr.bind
import vcsr.css

// --- public IR --------------------------------------------------------------

// A struct field discovered in the logic file. Signal fields carry their inner
// generic type (`vcsr.Signal[int]` → typ = 'int').
struct Field {
	name      string
	typ       string
	is_signal bool
}

// A signal field, as returned by `Component.signal_field`.
pub struct SignalField {
pub:
	name string
	typ  string
}

// HoistDecision says where a (possibly shared) child component's template lives.
pub enum HoistDecision {
	core        // shared across routes → one copy in core.wasm
	route_local // used by a single route → stays in that route's chunk
}

// Component is the analyzed file triplet: the struct's shape plus the compiled
// template and scoped styles, ready for codegen.
pub struct Component {
pub:
	name      string
	children  []string // PascalCase child-component tags used in the template
	fields    []Field
	methods   []string
	tmpl      slots.CompiledTemplate
	bplan     bind.BindingPlan
	style_src string // the scoped CSS (css.scope): style(), and injected by Template.instance()
}

// Generated is the emitted `name.gen.v` file.
pub struct Generated {
pub:
	filename              string
	source                string
	compiles_with_stock_v bool
}

// --- analyze ----------------------------------------------------------------

@[params]
pub struct AnalyzeInput {
pub:
	v    string // the logic file (.v): @[vcsr.Component] struct + handlers
	html string // the template file (.html)
	css  string // the styles file (.css), optional
}

// analyze pairs the triplet, resolves the template against the struct, and
// returns the Component IR. An unknown reference/handler, or a missing template,
// is a build error.
pub fn analyze(input AnalyzeInput) !Component {
	name, fields, methods := parse_logic(input.v)!
	if input.html.trim_space() == '' {
		return error('component ${name} has no template (.html)')
	}
	tree := parser.parse_template(input.html)!

	mut children := []string{}
	collect_children(tree.root, mut children)

	// styles are scoped by attribute: every skeleton element carries the
	// component's scope attribute and every rule's last compound requires it
	// (css.scope). Rules naming a class the template never uses are dropped,
	// unless a `:class` binding can produce any class at run time.
	has_css := input.css.trim_space() != ''
	mut style := ''
	if has_css {
		mut used := []string{}
		dynamic := collect_classes(tree.root, mut used)
		scoped := if dynamic {
			css.scope(name, input.css) or { return error('${name}.css: ${err.msg()}') }
		} else {
			css.scope(name, input.css, used_classes: used) or {
				return error('${name}.css: ${err.msg()}')
			}
		}
		style = scoped.css
	}
	tmpl := slots.compile(tree, scope_attr: if has_css { css.scope_attr(name) } else { '' })!
	bplan := bind.plan(tmpl)!

	comp := Component{
		name:      name
		children:  children
		fields:    fields
		methods:   methods
		tmpl:      tmpl
		bplan:     bplan
		style_src: style
	}
	comp.check_node(tree.root, []string{})!
	return comp
}

// --- struct queries ---------------------------------------------------------

// signal_field returns the named signal field, or an error if absent.
pub fn (c &Component) signal_field(name string) !SignalField {
	for f in c.fields {
		if f.name == name && f.is_signal {
			return SignalField{
				name: f.name
				typ:  f.typ
			}
		}
	}
	return error('no signal field "${name}" in component ${c.name}')
}

// has_method reports whether the struct defines a method named `name`.
pub fn (c &Component) has_method(name string) bool {
	return name in c.methods
}

fn (c &Component) is_signal(name string) bool {
	for f in c.fields {
		if f.name == name && f.is_signal {
			return true
		}
	}
	return false
}

fn (c &Component) is_field(name string) bool {
	for f in c.fields {
		if f.name == name {
			return true
		}
	}
	return false
}

// resolves_ref reports whether a template reference (`{{ name }}`) names a field
// or method of the struct.
pub fn (c &Component) resolves_ref(name string) bool {
	return c.is_field(name) || c.has_method(name)
}

// resolves_handler reports whether an event handler names a method.
pub fn (c &Component) resolves_handler(name string) bool {
	return c.has_method(name)
}

// --- reference resolution (the type-check) ----------------------------------

// check_node walks the AST validating that every reactive expression resolves
// in the component's scope. `locals` carries @for loop variables in scope. Props
// and events FORWARDED to child components are not checked here — they resolve
// against the child's struct (a cross-component concern, see COMPONENTS.md).
fn (c &Component) check_node(node ast.Node, locals []string) ! {
	mut scope := locals.clone()
	if e := node.each {
		c.check_expr(e.source_expr, locals, false)! // source resolves in outer scope
		scope << e.item_name
		if e.key_expr != '' {
			c.check_expr(e.key_expr, scope, false)!
		}
	}
	if cd := node.cond {
		c.check_expr(cd.expr, scope, false)!
	}
	match node.kind {
		.interpolation {
			c.check_expr(node.expr, scope, false)!
		}
		.element {
			for ev in node.events {
				c.check_expr(ev.handler_expr, scope, true)!
			}
			for ab in node.attr_bindings {
				c.check_expr(ab.expr, scope, false)!
			}
			if b := node.binding {
				c.check_expr(b.target_expr, scope, false)!
			}
			for cb in node.class_bindings {
				c.check_expr(cb.expr, scope, false)!
			}
		}
		else {} // .text: nothing; .component: forwarded refs resolved later
	}

	for child in node.children {
		c.check_node(child, scope)!
	}
}

fn (c &Component) check_expr(expr string, scope []string, is_handler bool) ! {
	for id in bind.free_idents(expr) {
		if id in scope || c.resolves_ref(id) {
			continue
		}
		if is_handler {
			return error('unknown handler "${id}" in component ${c.name}')
		}
		return error('unknown reference "${id}" in component ${c.name}')
	}
}

// --- codegen: PLAIN V, no compiler builtins ---------------------------------

// codegen emits `name.gen.v`: plain V implementing view()/style(), importing
// only vcsr.runtime. Contains no `$vui`/`$css`/`$`-builtin of any kind.
pub fn (c &Component) codegen() !Generated {
	recv := c.recv()
	lower := c.name.to_lower()
	mut b := strings.new_builder(512)

	b.write_string('// ${lower}.gen.v — GENERATED by vcsr. Do not edit.\n')
	b.write_string('// Plain V; imports only the vcsr runtime (no compiler builtins).\n')
	b.write_string('module main\n\n')
	b.write_string('import vcsr.runtime\n\n')

	c.emit_template(mut b, '', c.tmpl)

	// view(): clone the template once, wire each slot to the reactive runtime via
	// the closure-free bind_*_ctx API, passing the receiver as the ctx pointer.
	b.write_string('pub fn (mut ${recv} ${c.name}) view() runtime.View {\n')
	b.write_string('\tmut ins := __${lower}_tpl.instance()\n')
	c.emit_binds(mut b, '', c.tmpl, 'voidptr(&${recv})')
	b.write_string('\treturn ins.view()\n')
	b.write_string('}\n\n')

	// style(): the component-scoped stylesheet, as a plain string
	b.write_string('pub fn (${recv} ${c.name}) style() string {\n')
	b.write_string("\treturn '${esc(c.style_src)}'\n")
	b.write_string('}\n')

	return Generated{
		filename:              '${lower}.gen.v'
		source:                b.str()
		compiles_with_stock_v: !uses_comptime_builtin(c.tmpl) // no `$vui`/`$css`/… → stock V compiles it
	}
}

// emit_template writes one template: the component's own (`id` is '') or the
// row of a block (`r2_` is the row of slot 2, `r2e0_` its first @else branch,
// `r2_r0_` a row inside that row). First the static skeleton + slot table,
// embedded as a plain const; then what each slot binds to: TOP-LEVEL fns
// (closure-free, so they run on wasm — see signal.v / docs/WEB-API-SUPPORT.md)
// that take the component as a `voidptr` ctx.
fn (c &Component) emit_template(mut b strings.Builder, id string, ct slots.CompiledTemplate) {
	b.write_string('const __${c.name.to_lower()}_${id}tpl = runtime.Template{\n')
	b.write_string("\thtml:  '${esc(ct.html)}'\n")
	b.write_string('\tslots: [\n')
	for s in ct.slots {
		b.write_string('\t\truntime.SlotDesc{ kind: .${slot_kind_name(s.kind)}, path: ${render_path(s.path)}')
		if s.anchor >= 0 {
			b.write_string(', anchor: ${s.anchor}')
		}
		if s.name != '' {
			b.write_string(", name: '${esc(s.name)}'")
		}
		b.write_string(' },\n')
	}
	b.write_string('\t]\n')
	if id == '' && c.style_src != '' {
		// injected once per component by instance() (host_add_style on wasm)
		b.write_string("\tcss:   '${esc(c.style_src)}'\n")
	}
	if ct.wrap != '' {
		b.write_string("\twrap:  '${ct.wrap}'\n")
	}
	b.write_string('}\n\n')

	for i, s in ct.slots {
		if s.kind == .cond {
			c.emit_if(mut b, id, i, s)
		} else {
			c.emit_slot_helper(mut b, id, i, s)
		}
	}
}

// emit_binds writes the closure-free runtime binding calls for the slots of
// template `id`, in a fn that holds its clone as `ins` and the component as
// the ctx pointer `ctx`.
fn (c &Component) emit_binds(mut b strings.Builder, id string, ct slots.CompiledTemplate, ctx string) {
	for i, s in ct.slots {
		slot := '${c.name.to_lower()}_${id}slot${i}'
		match s.kind {
			.text {
				b.write_string('\truntime.bind_text_ctx(mut ins, ${i}, ${ctx}, ${slot}_get)\n')
			}
			.attr {
				b.write_string("\truntime.bind_attr_ctx(mut ins, ${i}, '${esc(s.name)}', ${ctx}, ${slot}_get)\n")
			}
			.event {
				b.write_string('\truntime.bind_event_ctx(mut ins, ${i}, ${ctx}, ${slot}_evt)\n')
			}
			.bind {
				b.write_string('\truntime.bind_value_ctx(mut ins, ${i}, ${ctx}, ${slot}_get, ${slot}_set)\n')
			}
			.cond {
				b.write_string('\truntime.bind_if_ctx(mut ins, ${i}, ${ctx}, ${slot}_pick, ${slot}_build)\n')
			}
			.list {
				b.write_string('\truntime.bind_list_ctx(mut ins, ${i}, ${ctx}, ${slot}_get)\n')
			}
			.toggle {
				b.write_string('\truntime.bind_toggle_ctx(mut ins, ${i}, ${ctx}, ${slot}_get)\n')
			}
			.classes {
				b.write_string('\truntime.bind_classes_ctx(mut ins, ${i}, ${ctx}, ${slot}_get)\n')
			}
		}
	}
}

// emit_fn writes a top-level helper `fn <sig> {…}` that takes the component as
// `ctxp voidptr`. It casts it back only when `body` names the receiver: the
// closure-free equivalent of capturing it. A helper that does not need the
// component names the parameter `_`, so V has nothing unused to report.
fn (c &Component) emit_fn(mut b strings.Builder, sig string, body string) {
	recv := c.recv()
	uses_recv := bind.tokens(body).any(it.kind == .ident && it.text == recv)
	b.write_string('fn ${if uses_recv { sig } else { sig.replace('ctxp voidptr', '_ voidptr') }} {\n')
	if uses_recv {
		b.write_string('\tmut ${recv} := unsafe { &${c.name}(ctxp) }\n')
	}
	b.write_string('\t${body}\n}\n\n')
}

// emit_slot_helper writes the helper fn(s) slot `i` of template `id` binds to:
// they evaluate the slot's expression against the component.
fn (c &Component) emit_slot_helper(mut b strings.Builder, id string, i int, s slots.SlotDesc) {
	slot := '${c.name.to_lower()}_${id}slot${i}'
	match s.kind {
		.text {
			c.emit_fn(mut b, '${slot}_get(ctxp voidptr) string', 'return ${c.text_value(s)}')
		}
		.attr, .classes {
			c.emit_fn(mut b, '${slot}_get(ctxp voidptr) string', 'return runtime.to_str(${c.qualify(s.expr, true)})')
		}
		.event {
			call := if is_bare_ident(s.handler) && c.has_method(s.handler) {
				'${c.recv()}.${s.handler}()'
			} else {
				c.qualify(s.handler, false)
			}
			c.emit_fn(mut b, '${slot}_evt(ctxp voidptr)', call)
		}
		.bind {
			c.emit_fn(mut b, '${slot}_get(ctxp voidptr) string', 'return runtime.to_str(${c.qualify(s.target_expr, true)})')
			c.emit_fn(mut b, '${slot}_set(ctxp voidptr, v string)', c.qualify(s.target_expr.trim_space() +
				'.set', false) + '(v)')
		}
		.list {
			c.emit_fn(mut b, '${slot}_get(ctxp voidptr) int', 'return ${c.list_count(s.source_expr)}')
		}
		.toggle {
			c.emit_fn(mut b, '${slot}_get(ctxp voidptr) bool', 'return ${c.qualify(s.expr, true)}')
		}
		.cond {} // see emit_if
	}
}

// Branch is one branch of an @if chain: its condition ('' for @else), its row,
// and the id of the row's template.
struct Branch {
	cond string
	row  slots.CompiledTemplate
	id   string
}

// renders is false for a branch whose element is a child component: it leaves
// only its anchor, and nothing mounts there until child components render
// (roadmap 7).
fn (br Branch) renders() bool {
	return br.row.html != slots.anchor_html
}

// emit_if writes what the @if chain at slot `i` of template `id` binds to: each
// branch's row template and the fn that builds its view, then `pick` (which
// branch holds, by its index in the chain, -1 for none) and `build`.
fn (c &Component) emit_if(mut b strings.Builder, id string, i int, s slots.SlotDesc) {
	lower := c.name.to_lower()
	row_id := '${id}r${i}'
	mut chain := [Branch{s.cond_expr, s.row, '${row_id}_'}]
	for k, e in s.elses {
		chain << Branch{e.cond_expr, e.row, '${row_id}e${k}_'}
	}
	for br in chain {
		if !br.renders() {
			continue
		}
		c.emit_template(mut b, br.id, br.row)
		ctxp := if br.row.slots.len > 0 { 'ctxp' } else { '_' } // no slot: nothing reads it
		b.write_string('fn ${lower}_${br.id}view(${ctxp} voidptr) runtime.View {\n')
		b.write_string('\tmut ins := __${lower}_${br.id}tpl.instance()\n')
		c.emit_binds(mut b, br.id, br.row, 'ctxp')
		b.write_string('\treturn ins.view()\n}\n\n')
	}

	mut pick := []string{}
	for n, br in chain {
		branch := if br.renders() { '${n}' } else { '-1 // a child component: nothing to show yet' }
		if br.cond == '' {
			pick << 'return ${branch}'
		} else {
			// through a variable: V takes no `match` or `if` expression as an
			// if's condition
			pick << 'holds${n} := ${c.qualify(br.cond, true)}'
			pick << 'if holds${n} {\n\t\treturn ${branch}\n\t}'
		}
	}
	if chain.last().cond != '' {
		pick << 'return -1'
	}
	c.emit_fn(mut b, '${lower}_${id}slot${i}_pick(ctxp voidptr) int', pick.join('\n\t'))

	mut arms := []int{} // the branches that render, by index in the chain…
	mut calls := []string{} // …and the call that builds each one's view
	for n, br in chain {
		if br.renders() {
			arms << n
			calls << '${lower}_${br.id}view(ctxp)'
		}
	}
	ctxp := if calls.len > 0 { 'ctxp' } else { '_' }
	branch := if calls.len > 1 { 'branch' } else { '_' }
	b.write_string('fn ${lower}_${id}slot${i}_build(${ctxp} voidptr, ${branch} int) runtime.View {\n')
	if calls.len == 0 {
		b.write_string('\treturn runtime.View{}\n')
	} else if calls.len == 1 {
		b.write_string('\treturn ${calls[0]}\n')
	} else {
		b.write_string('\treturn match branch {\n')
		for k in 0 .. calls.len - 1 {
			b.write_string('\t\t${arms[k]} { ${calls[k]} }\n')
		}
		b.write_string('\t\telse { ${calls.last()} }\n')
		b.write_string('\t}\n')
	}
	b.write_string('}\n\n')
}

// text_value renders a text slot's value as a V string expression: its literal
// parts and the `runtime.to_str` of each interpolated expression, concatenated.
fn (c &Component) text_value(s slots.SlotDesc) string {
	mut pieces := []string{}
	for part in s.parts {
		if part.is_expr {
			pieces << 'runtime.to_str(${c.qualify(part.text, true)})'
		} else if part.text != '' {
			pieces << "'${esc(part.text)}'"
		}
	}
	if pieces.len == 0 {
		return "''"
	}
	return pieces.join(' + ')
}

// qualify rewrites a template expression's free identifiers into receiver-scoped
// V. A signal field is the Signal (`recv.name`) only where its own API follows
// (`name.set(…)`, `.update`, `.get`, `.peek`) or it is passed as `mut name` or
// `&name`, and its value (`recv.name.get()`) everywhere else. A computed method is called in a value context
// (`{{ doubled }}` → `recv.doubled()`) and stays a method value in a handler;
// inside `${}` it is always a value. A plain field becomes `recv.name`, and
// anything else (a @for loop variable, an external) is left as is. It works on
// bind.tokens, so member tails and literals pass through untouched. A member
// named like a V keyword (`type`, `go`, `match`) is qualified too, except where
// V reads the name as syntax (see bind.soft_keyword_is_syntax).
fn (c &Component) qualify(expr string, value_ctx bool) string {
	recv := c.recv()
	toks := bind.tokens(expr)
	mut out := strings.new_builder(expr.len + 16)
	mut interp := 0 // depth of the `${…}` we are in
	for i, t in toks {
		if t.kind == .interp {
			interp += if t.text == '}' { -1 } else { 1 }
		}
		is_ref := t.kind == .ident || (t.kind == .keyword && t.text !in ['true', 'false', 'none']
			&& c.resolves_ref(t.text)
			&& !(bind.is_soft_keyword(t.text) && bind.soft_keyword_is_syntax(toks, i)))
		if !is_ref {
			out.write_string(t.text)
			continue
		}
		name := t.text
		if c.is_signal(name) {
			signal_itself := next_is_signal_api(toks, i) || prev_is_mut_or_ref(toks, i)
			out.write_string('${recv}.${name}' + if signal_itself { '' } else { '.get()' })
		} else if c.has_method(name) && !c.is_field(name) {
			if (value_ctx || interp > 0) && !bind.next_is_call(toks, i) {
				out.write_string('${recv}.${name}()')
			} else {
				out.write_string('${recv}.${name}')
			}
		} else if c.is_field(name) {
			out.write_string('${recv}.${name}')
		} else {
			out.write_string(name) // loop variable or external symbol
		}
	}
	return out.str()
}

// next_is_signal_api reports whether toks[i] is followed by `.get`, `.peek`,
// `.set` or `.update`: the Signal itself is meant there, not its value.
fn next_is_signal_api(toks []bind.Token, i int) bool {
	mut k := i + 1
	for k < toks.len && toks[k].kind == .space {
		k++
	}
	if k >= toks.len || toks[k].text != '.' {
		return false
	}
	k++
	for k < toks.len && toks[k].kind == .space {
		k++
	}
	return k < toks.len && toks[k].kind == .member && toks[k].text in ['get', 'peek', 'set', 'update']
}

// prev_is_mut_or_ref reports whether toks[i] is passed as `mut x` or `&x`: the
// Signal itself goes to a method that takes one.
fn prev_is_mut_or_ref(toks []bind.Token, i int) bool {
	mut k := i - 1
	for k >= 0 && toks[k].kind == .space {
		k--
	}
	if k < 0 || toks[k].text != '&' {
		return k >= 0 && toks[k].text == 'mut'
	}
	// `&` takes a reference only where an operand starts; after one it is the
	// binary `&`, and right after another `&` it ends `&&`
	k--
	if k >= 0 && toks[k].text == '&' {
		return false
	}
	for k >= 0 && toks[k].kind == .space {
		k--
	}
	return k < 0 || (toks[k].kind == .punct && toks[k].text !in [')', ']', '}'])
		|| (toks[k].kind == .keyword && toks[k].text in ['if', 'else', 'in', 'or', 'return', 'match'])
}

// list_count renders the item count of a @for source as V. A range (`0..n`) has
// no `.len`, so it is `hi - lo` (never negative); anything else is `(source).len`.
fn (c &Component) list_count(source string) string {
	toks := bind.tokens(source)
	mut depth := 0
	for k := 0; k + 1 < toks.len; k++ {
		t := toks[k].text
		if toks[k].kind == .punct && t in ['(', '[', '{'] {
			depth++
		} else if toks[k].kind == .punct && t in [')', ']', '}'] {
			depth--
		} else if depth == 0 && t == '.' && toks[k + 1].text == '.' {
			lo := c.qualify(toks[..k].map(it.text).join(''), true).trim_space()
			hi := c.qualify(toks[k + 2..].map(it.text).join(''), true).trim_space()
			return 'if (${hi}) > (${lo}) { (${hi}) - (${lo}) } else { 0 }'
		}
	}
	return '(${c.qualify(source, true)}).len'
}

fn (c &Component) recv() string {
	if c.name.len == 0 {
		return 'self'
	}
	return c.name[0..1].to_lower()
}

// --- composition / hoisting -------------------------------------------------

@[params]
pub struct HoistInput {
pub:
	name           string
	used_by_routes []string
}

// decide_hoist places a child component: shared across ≥2 routes → core (one
// copy, reused cross-chunk); used by a single route → route-local. This is the
// same usage signal that drives inline-vs-boundary (see COMPONENTS.md §4).
pub fn decide_hoist(input HoistInput) HoistDecision {
	if input.used_by_routes.len >= 2 {
		return .core
	}
	return .route_local
}

// --- logic-file parsing -----------------------------------------------------

// parse_logic extracts the component struct's name, fields, and method names
// from the `.v` logic file. It is a focused scan, not a full V parser: enough to
// resolve template references and emit codegen receivers.
fn parse_logic(src string) !(string, []Field, []string) {
	// Start at the attribute that marks the component, so that neither another
	// struct of the file nor a "struct" in a comment is taken for it.
	si := find_word_from(src, 'struct', component_mark(src))
	if si < 0 {
		return error('no @[vcsr.Component] struct found in logic file')
	}
	mut j := si + 'struct'.len
	for j < src.len && is_space(src[j]) {
		j++
	}
	ns := j
	for j < src.len && bind.is_ident_part(src[j]) {
		j++
	}
	name := src[ns..j]
	if name == '' {
		return error('struct keyword not followed by a name')
	}
	for j < src.len && src[j] != `{` {
		j++
	}
	if j >= src.len {
		return error('struct ${name} has no body')
	}
	body_start := j + 1
	mut depth := 1
	mut k := body_start
	for k < src.len && depth > 0 {
		if src[k] == `{` {
			depth++
		} else if src[k] == `}` {
			depth--
			if depth == 0 {
				break
			}
		}
		k++
	}
	body := src[body_start..k]
	return name, parse_fields(body), parse_methods(src, name)
}

// component_mark is where the attribute that marks the component's struct starts
// (0 if there is none): `@[vcsr.Component]`, alone or beside others
// (`@[vcsr.Component; heap]`). `@[component]` is how it was written before V
// refused attributes that nothing declares. An attribute begins its line, so one
// that a comment mentions is not taken for it.
fn component_mark(src string) int {
	mut at := 0
	for line in src.split('\n') {
		text := line.trim_space()
		if text.starts_with('@[') {
			names := text[2..].all_before(']').split(';').map(it.trim_space())
			if names.any(it == 'component' || it.all_after_last('.') == 'Component') {
				return at
			}
		}
		at += line.len + 1
	}
	return 0
}

fn parse_fields(body string) []Field {
	mut out := []Field{}
	for raw in body.split('\n') {
		line := raw.trim_space()
		if line == '' || line.starts_with('//') {
			continue
		}
		// access-modifier line: `mut:`, `pub:`, `pub mut:`, …
		if line.ends_with(':') {
			head := line.trim_right(':').trim_space()
			if head in ['', 'pub', 'mut', 'pub mut', 'global', '__global', 'module'] {
				continue
			}
		}
		// embedded struct (`Base`): a single token, no field name
		if !line.contains(' ') && !line.contains('\t') {
			continue
		}
		// `name type [= default]`
		mut p := 0
		for p < line.len && !is_space(line[p]) {
			p++
		}
		fname := line[0..p]
		if fname == '' || !bind.is_ident_start(fname[0]) {
			continue
		}
		for p < line.len && is_space(line[p]) {
			p++
		}
		mut q := p
		for q < line.len && line[q] != `=` {
			q++
		}
		typ_str := line[p..q].trim_space()
		mut typ := typ_str
		mut is_sig := false
		gi := index_of(typ_str, 'Signal[', 0)
		if gi >= 0 {
			inner := gi + 'Signal['.len
			mut d := 1
			mut r := inner
			for r < typ_str.len && d > 0 {
				if typ_str[r] == `[` {
					d++
				} else if typ_str[r] == `]` {
					d--
					if d == 0 {
						break
					}
				}
				r++
			}
			typ = typ_str[inner..r]
			is_sig = true
		}
		out << Field{
			name:      fname
			typ:       typ
			is_signal: is_sig
		}
	}
	return out
}

fn parse_methods(src string, struct_name string) []string {
	mut out := []string{}
	mut i := 0
	for {
		fi := find_word_from(src, 'fn', i)
		if fi < 0 {
			break
		}
		mut j := fi + 'fn'.len
		for j < src.len && is_space(src[j]) {
			j++
		}
		if j >= src.len || src[j] != `(` {
			i = fi + 'fn'.len // `fn name(` (free function) or unexpected → not a method
			continue
		}
		rec_start := j + 1
		mut depth := 1
		mut k := rec_start
		for k < src.len && depth > 0 {
			if src[k] == `(` {
				depth++
			} else if src[k] == `)` {
				depth--
				if depth == 0 {
					break
				}
			}
			k++
		}
		recv := src[rec_start..k].trim_space() // e.g. `mut c Counter`
		toks := recv.split(' ').filter(it.trim_space() != '')
		mut m := k + 1
		for m < src.len && is_space(src[m]) {
			m++
		}
		mstart := m
		for m < src.len && bind.is_ident_part(src[m]) {
			m++
		}
		mname := src[mstart..m]
		if toks.len > 0 {
			rtyp := toks[toks.len - 1].trim_left('&')
			if rtyp == struct_name && mname != '' {
				out << mname
			}
		}
		i = if m > fi { m } else { fi + 'fn'.len }
	}
	return out
}

// --- small helpers ----------------------------------------------------------

// collect_classes gathers the class names a template's elements can carry: the
// static `class` attributes and the `class:name` bindings. It reports whether a
// `:class` binding makes the set dynamic (then nothing can be tree-shaken).
fn collect_classes(node ast.Node, mut out []string) bool {
	mut dynamic := node.attr_bindings.any(it.name.to_lower() == 'class')
	for a in node.attrs {
		if a.name.to_lower() == 'class' {
			out << a.value.fields()
		}
	}
	for cb in node.class_bindings {
		out << cb.name
	}
	for child in node.children {
		if collect_classes(child, mut out) {
			dynamic = true
		}
	}
	return dynamic
}

fn collect_children(node ast.Node, mut out []string) {
	if node.kind == .component && node.tag !in out {
		out << node.tag
	}
	for child in node.children {
		collect_children(child, mut out)
	}
}

fn slot_kind_name(k slots.SlotKind) string {
	return match k {
		.text { 'text' }
		.attr { 'attr' }
		.event { 'event' }
		.bind { 'bind' }
		.cond { 'cond' }
		.list { 'list' }
		.toggle { 'toggle' }
		.classes { 'classes' }
	}
}

fn render_path(p []int) string {
	if p.len == 0 {
		return '[]int{}'
	}
	mut parts := []string{cap: p.len}
	for n in p {
		parts << n.str()
	}
	return '[' + parts.join(', ') + ']'
}

// esc makes `s` safe to embed inside a single-quoted V string literal: escapes
// backslashes, quotes, and `$` (which would otherwise start an interpolation).
fn esc(s string) string {
	return s.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$')
}

// uses_comptime_builtin reports whether a template's expressions (its rows'
// too), the only code the template puts in the generated file, use a
// compile-time builtin (`$vui`, `$embed_file`, `$if`, …): a `$` in code followed
// by a name. `$` inside a string literal (`'$USD'`) is text; vcsr's own code and
// the escaped template text never contain one.
fn uses_comptime_builtin(ct slots.CompiledTemplate) bool {
	for s in ct.slots {
		mut exprs := s.text_exprs()
		exprs << [s.expr, s.handler, s.target_expr, s.cond_expr, s.source_expr, s.key_expr]
		exprs << s.elses.map(it.cond_expr)
		for e in exprs {
			toks := bind.tokens(e)
			for k := 0; k + 1 < toks.len; k++ {
				if toks[k].kind == .punct && toks[k].text == '$'
					&& toks[k + 1].kind in [.ident, .keyword, .member] {
					return true
				}
			}
		}
		if uses_comptime_builtin(s.row) || s.elses.any(uses_comptime_builtin(it.row)) {
			return true
		}
	}
	return false
}

fn is_bare_ident(s string) bool {
	if s == '' || !bind.is_ident_start(s[0]) {
		return false
	}
	for ch in s {
		if !bind.is_ident_part(ch) {
			return false
		}
	}
	return true
}

fn is_space(c u8) bool {
	return c == ` ` || c == `\t` || c == `\n` || c == `\r`
}

fn index_of(s string, sub string, from int) int {
	if sub == '' {
		return from
	}
	mut i := if from < 0 { 0 } else { from }
	for i + sub.len <= s.len {
		if s[i..i + sub.len] == sub {
			return i
		}
		i++
	}
	return -1
}

// find_word_from finds `word` as a whole token (identifier-bounded) at or after
// `from`, or -1.
fn find_word_from(src string, word string, from int) int {
	mut i := if from < 0 { 0 } else { from }
	for {
		idx := index_of(src, word, i)
		if idx < 0 {
			return -1
		}
		before_ok := idx == 0 || !bind.is_ident_part(src[idx - 1])
		after := idx + word.len
		after_ok := after >= src.len || !bind.is_ident_part(src[after])
		if before_ok && after_ok {
			return idx
		}
		i = idx + 1
	}
	return -1
}
