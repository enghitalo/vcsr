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
	Logic
	known  map[string]Logic // the components its template can use, by name
	tree   ast.Tree
	source string // its struct, if vcsr writes that too (see routes.v)
pub:
	children  []string // PascalCase child-component tags used in the template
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
	// the components beside it, which its template can use, by name (see read_logic)
	components map[string]Logic
}

// analyze pairs the triplet, resolves the template against the struct, and
// returns the Component IR. An unknown reference/handler, or a missing template,
// is a build error.
pub fn analyze(input AnalyzeInput) !Component {
	logic := read_logic(input.v)!
	name := logic.name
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

	mut known := input.components.clone()
	known[name] = logic
	comp := Component{
		Logic:     logic
		known:     known
		tree:      tree
		children:  children
		tmpl:      tmpl
		bplan:     bplan
		style_src: style
	}
	comp.check_node(tree.root, comp.scope_of([]))!
	return comp
}

// --- struct queries ---------------------------------------------------------

// signal_field returns the named signal field, or an error if absent.
pub fn (c &Component) signal_field(name string) !SignalField {
	if f := c.field(name) {
		if f.kind == .signal {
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

// kind_of_field is what the field `name` is, or none if there is no such field.
fn (c &Component) kind_of_field(name string) ?FieldKind {
	f := c.field(name)?
	return f.kind
}

// is_cell reports whether `name` is a field that a value is read from: a signal or a prop.
fn (c &Component) is_cell(name string) bool {
	kind := c.kind_of_field(name) or { return false }
	return kind in [.signal, .prop]
}

fn (c &Component) is_field(name string) bool {
	return c.field(name) != none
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
// in the component's scope, and is of a type that can be where it is (see check.v).
// `outer` has the variables of the @for blocks around the node. What a tag gives to a child
// component is of this scope too; what it is given to is checked where the code is
// generated (see child.v).
fn (c &Component) check_node(node ast.Node, outer Scope) ! {
	if node.kind == .element && node.tag in c.known {
		return c.wrong(node.pos, '<${node.tag}> is HTML, in capitals too, so the component ${node.tag} needs another name')
	}
	mut scope := outer
	if e := node.each {
		c.check_expr(node, e.source_expr, outer, false)! // source resolves in outer scope
		for v in [e.index_name, e.item_name].filter(it != '') {
			if !bind.can_be_variable(v) || v in ['runtime', 'vcsr', 'ctxp', c.mod] {
				return c.wrong(node.pos, '@for over `${e.source_expr}`: the generated code cannot have a variable called `${v}`')
			}
		}
		if e.item_name != '' && e.item_name == e.index_name {
			return c.wrong(node.pos, '@for over `${e.source_expr}`: the index and the item are both called `${e.item_name}`')
		}
		source := c.source_of(e.source_expr, outer) or { return c.wrong(node.pos, err.msg()) }
		scope = c.inside(outer, e.item_name, e.index_name, source) or {
			return c.wrong(node.pos, err.msg())
		}
		if e.key_expr != '' {
			c.check_value(node, ':key', e.key_expr, scope)!
		}
	}
	if cd := node.cond {
		c.check_condition(node, if node.is_else { '@else-if' } else { '@if' }, cd.expr, scope)!
	}
	if node.kind == .interpolation {
		c.check_value(node, '', node.expr, scope)!
	}
	for ev in node.events {
		c.check_expr(node, ev.handler_expr, scope, true)!
		c.check_handler(node, ev, scope)!
	}
	for ab in node.attr_bindings {
		if slots.is_flag(node, ab.name) {
			c.check_condition(node, ':${ab.name}', ab.expr, scope)!
		} else {
			c.check_value(node, ':${ab.name}', ab.expr, scope)!
		}
	}
	for p in node.props {
		c.check_expr(node, p.expr, scope, false)!
	}
	if b := node.binding {
		c.check_expr(node, b.target_expr, scope, false)!
		c.check_bind(node, b.target_expr, scope)!
	}
	for cb in node.class_bindings {
		c.check_condition(node, 'class:${cb.name}', cb.expr, scope)!
	}
	for child in node.children {
		c.check_node(child, scope)!
	}
}

fn (c &Component) check_expr(node ast.Node, expr string, scope Scope, is_handler bool) ! {
	toks := bind.tokens(expr)
	if !bind.brackets_match(toks) {
		return c.wrong(node.pos, '`${expr.trim_space()}` has a bracket without its pair')
	}
	if toks.len > 0 && toks.all(it.kind == .space) {
		return c.wrong(node.pos, '`${expr.trim_space()}` is only a comment')
	}
	for id in bind.free_idents(expr) {
		if scope.loop_of(id) != none || c.resolves_ref(id) || (id == bind.event_name && is_handler) {
			continue
		}
		what := if id == bind.event_name {
			'only the handler of an event has an ${id}'
		} else if is_handler {
			'unknown handler "${id}"'
		} else {
			'unknown reference "${id}"'
		}
		return c.wrong(node.pos, what)
	}
}

// wrong is the error of what is wrong at `pos` of the template.
fn (c &Component) wrong(pos int, what string) IError {
	return error('${what} (component ${c.name}, ${c.tree.at(pos)} of the template)')
}

// --- codegen: PLAIN V, no compiler builtins ---------------------------------

// codegen emits `name.gen.v`: plain V implementing view()/style(), importing
// only the vcsr runtime (and what the types of a child's props take, see child.v).
// Contains no `$vui`/`$css`/`$`-builtin of any kind.
pub fn (c &Component) codegen() !Generated {
	sc := c.scope_of([])
	recv := sc.recv
	lower := c.name.to_lower()
	mut b := strings.new_builder(512)

	b.write_string('// ${lower}.gen.v — GENERATED by vcsr. Do not edit.\n')
	b.write_string('// Plain V; imports only the vcsr runtime (no compiler builtins).\n')
	b.write_string('module ${c.mod}\n\n')
	for line in c.imports() {
		b.write_string('import ${line}\n')
	}
	b.write_string('\n')
	if c.source != '' {
		b.write_string(c.source + '\n')
	}

	if c.tmpl.is_child() {
		c.emit_child(mut b, '${lower}_root', c.tmpl.slots[0].child, sc)!
	} else {
		c.emit_template(mut b, '', c.tmpl, sc)!
	}
	hooks := ['on_mount', 'on_destroy'].filter(c.has_method(it))
	mut given := hooks.map('${it}: ${lower}_${it}')
	for hook in hooks {
		if c.types.takes['${c.name}.${hook}'] > 0 {
			return error('${hook}() of ${c.name} is called by its view, which has nothing to give it: it takes no argument')
		}
		c.emit_fn(mut b, sc, '${lower}_${hook}', '(ctxp voidptr)', '${recv}.${hook}()')
	}
	// an on_destroy(), also that of a component in this one, finds the props as they were
	// last (see vcsr.Prop.remember)
	asked := 'on_destroy' in hooks || c.children.len > 0
	props := if asked { c.fields.filter(it.kind == .prop) } else { []Field{} }
	if props.len > 0 {
		given << 'stay: ${lower}_stay'
		c.emit_fn(mut b, sc, '${lower}_stay', '(ctxp voidptr)', props.map('${recv}.${it.in_v}.stay()').join('\n\t'))
	}

	// view(): clone the template once, wire each slot to the reactive runtime via
	// the closure-free bind_*_ctx API, passing the receiver as the ctx pointer.
	b.write_string('pub fn (mut ${recv} ${c.name}) view() runtime.View {\n')
	for p in props {
		b.write_string('\t${recv}.${p.in_v}.remember()\n')
	}
	if c.tmpl.is_child() {
		b.write_string('\tmut ins := ${lower}_root_view(voidptr(&${recv})).instance()\n')
		if c.style_src != '' {
			b.write_string('\truntime.add_style(${recv}.style())\n')
		}
	} else {
		b.write_string('\tmut ins := __${lower}_tpl.instance()\n')
		c.emit_binds(mut b, '', c.tmpl, 'voidptr(&${recv})', sc)
	}
	if given.len > 0 {
		b.write_string('\truntime.bind_hooks_ctx(mut ins, voidptr(&${recv}), ${given.join(', ')})\n')
	}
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
// (closure-free, so they run on wasm — see signal.v)
// that take the component, or the row of the @for the template is in, as a
// `voidptr` ctx (see scope.v).
fn (c &Component) emit_template(mut b strings.Builder, id string, ct slots.CompiledTemplate, sc Scope) ! {
	if ct.is_child() {
		return // the row is the child's view, with the child's template
	}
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
		if s.modifiers.len > 0 {
			b.write_string(", mods: '${s.modifiers.join(' ')}'")
		}
		if s.keys.len > 0 {
			b.write_string(", keys: '${s.keys.join('\\n')}'")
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
		match s.kind {
			.cond { c.emit_if(mut b, id, i, s, sc)! }
			.list { c.emit_list(mut b, id, i, s, sc)! }
			.child { c.emit_child(mut b, '${c.name.to_lower()}_${id}slot${i}', s.child, sc)! }
			else { c.emit_slot_helper(mut b, id, i, s, sc) }
		}
	}
}

// emit_binds writes the closure-free runtime binding calls for the slots of
// template `id`, in a fn that holds its clone as `ins` and what its helpers take
// (the component, or a row) as the ctx pointer `ctx`.
fn (c &Component) emit_binds(mut b strings.Builder, id string, ct slots.CompiledTemplate, ctx string, sc Scope) {
	of := sc.params()
	for i, s in ct.slots {
		slot := '${c.name.to_lower()}_${id}slot${i}'
		match s.kind {
			.text {
				b.write_string('\truntime.bind_text_ctx(mut ins, ${i}, ${ctx}, ${slot}_get${of})\n')
			}
			.attr {
				b.write_string("\truntime.bind_attr_ctx(mut ins, ${i}, '${esc(s.name)}', ${ctx}, ${slot}_get${of})\n")
			}
			.flag {
				b.write_string('\truntime.bind_flag_ctx(mut ins, ${i}, ${ctx}, ${slot}_get${of})\n')
			}
			.value {
				b.write_string('\truntime.bind_shown_ctx(mut ins, ${i}, ${ctx}, ${slot}_give${of})\n')
			}
			.event {
				b.write_string('\truntime.bind_event_ctx(mut ins, ${i}, ${ctx}, ${slot}_evt${of})\n')
			}
			.bind {
				b.write_string('\truntime.bind_value_ctx(mut ins, ${i}, ${ctx}, ${slot}_give${of}, ${slot}_set${of})\n')
			}
			.cond {
				b.write_string('\truntime.bind_if_ctx(mut ins, ${i}, ${ctx}, ${slot}_pick${of}, ${slot}_build${of})\n')
			}
			.list {
				b.write_string('\truntime.bind_list_ctx(mut ins, ${i}, ${ctx}, ${slot}_read${of})\n')
			}
			.toggle {
				b.write_string('\truntime.bind_toggle_ctx(mut ins, ${i}, ${ctx}, ${slot}_get${of})\n')
			}
			.classes {
				b.write_string('\truntime.bind_classes_ctx(mut ins, ${i}, ${ctx}, ${slot}_get${of})\n')
			}
			.child {
				b.write_string('\truntime.bind_child_ctx(mut ins, ${i}, ${ctx}, ${slot}_view${of})\n')
			}
		}
	}
}

// emit_fn writes the top-level helper `fn <name><sig> {…}`, which takes its
// context as `ctxp voidptr`. It casts that back only to what `body` names (see
// locals): the closure-free equivalent of capturing it. A helper that needs nothing
// of it names the parameter `_`, so V has nothing unused to report.
fn (c &Component) emit_fn(mut b strings.Builder, sc Scope, name string, sig string, body string) {
	c.emit_fn_that_reads(mut b, sc, name, sig, body, body)
}

// emit_fn_that_reads is emit_fn for a `body` that has names of its own: only `reads` is
// looked through for those of the template.
fn (c &Component) emit_fn_that_reads(mut b strings.Builder, sc Scope, name string, sig string, body string, reads string) {
	locals := c.locals(sc, reads, 0)
	uses_ctxp := locals.len > 0 || bind.tokens(body).any(it.kind == .ident && it.text == 'ctxp')
	params := if uses_ctxp { sig } else { sig.replace('ctxp voidptr', '_ voidptr') }
	b.write_string('fn ${name}${sc.params()}${params} {\n')
	for l in locals {
		b.write_string('\t${l}\n')
	}
	b.write_string('\t${body}\n}\n\n')
}

// emit_slot_helper writes the helper fn(s) slot `i` of template `id` binds to:
// they evaluate the slot's expression in the scope the template is in.
fn (c &Component) emit_slot_helper(mut b strings.Builder, id string, i int, s slots.SlotDesc, sc Scope) {
	slot := '${c.name.to_lower()}_${id}slot${i}'
	match s.kind {
		.text {
			c.emit_fn(mut b, sc, '${slot}_get', '(ctxp voidptr) string', c.text_value(s, sc))
		}
		.attr, .classes {
			c.emit_fn(mut b, sc, '${slot}_get', '(ctxp voidptr) string', c.string_value(c.qualify(s.expr, true, sc), sc))
		}
		.value {
			c.emit_give(mut b, sc, slot, c.qualify(s.expr, true, sc))
		}
		.event {
			// what the handler asks of the event is read once, before it runs
			event := if asks_event(s.handler) {
				'${sc.name('event')} := runtime.event()\n\t'
			} else {
				''
			}
			c.emit_fn(mut b, sc, '${slot}_evt', '(ctxp voidptr)', event + c.handler(s.handler, sc))
		}
		.bind {
			// the target is a signal: one of the component's, or an item's
			target := bind.code(s.target_expr)
			v := sc.name('v')
			c.emit_give(mut b, sc, slot, c.qualify(target + '.get', false, sc) + '()')
			// a field gives text: the signal's own type says what that text is
			c.emit_fn(mut b, sc, '${slot}_set', '(ctxp voidptr, ${v} string)', c.set_from_text(target, v, sc))
		}
		.toggle, .flag {
			c.emit_fn(mut b, sc, '${slot}_get', '(ctxp voidptr) bool', 'return ${c.qualify(s.expr, true, sc)}')
		}
		.cond, .list, .child {} // see emit_if, emit_list and emit_child
	}
}

// emit_give writes the fn that gives a form field `value`, V code. What a text says in the
// type of that value is for the runtime to know (see runtime.give_value).
fn (c &Component) emit_give(mut b strings.Builder, sc Scope, slot string, value string) {
	field := sc.name('field')
	mut lines := []string{}
	lines << 'runtime.give_value(${field}, ' + c.argument(value, sc, mut lines) + ')'
	c.emit_fn(mut b, sc, '${slot}_give', '(ctxp voidptr, ${field} voidptr)', lines.join('\n\t'))
}

// handler is the statement that runs the handler `expr` of an event: a method alone is
// called.
fn (c &Component) handler(expr string, sc Scope) string {
	code := bind.code(expr)
	return if is_bare_ident(code) && c.has_method(code) {
		'${sc.recv}.${code}()'
	} else {
		c.qualify(code, false, sc)
	}
}

fn asks_event(handler string) bool {
	return bind.event_name in bind.free_idents(handler)
}

// Branch is one branch of an @if chain: its condition ('' for @else), its row,
// and the id of the row's template.
struct Branch {
	cond string
	row  slots.CompiledTemplate
	id   string
}

// emit_view writes the fn that builds the view of row template `id`: a branch of an
// @if, or a row of a @for.
fn (c &Component) emit_view(mut b strings.Builder, id string, ct slots.CompiledTemplate, sc Scope) ! {
	lower := c.name.to_lower()
	if ct.is_child() {
		c.emit_child(mut b, '${lower}_${id}'.all_before_last('_'), ct.slots[0].child, sc)!
		return
	}
	ctxp := if ct.slots.len > 0 { 'ctxp' } else { '_' }
	b.write_string('fn ${lower}_${id}view${sc.params()}(${ctxp} voidptr) runtime.View {\n')
	b.write_string('\tmut ins := __${lower}_${id}tpl.instance()\n')
	c.emit_binds(mut b, id, ct, 'ctxp', sc)
	b.write_string('\treturn ins.view()\n}\n\n')
}

// emit_if writes what the @if chain at slot `i` of template `id` binds to: each
// branch's row template and the fn that builds its view, then `pick` (which
// branch holds, by its index in the chain, -1 for none) and `build`.
fn (c &Component) emit_if(mut b strings.Builder, id string, i int, s slots.SlotDesc, sc Scope) ! {
	lower := c.name.to_lower()
	row_id := '${id}r${i}'
	mut chain := [Branch{s.cond_expr, s.row, '${row_id}_'}]
	for k, e in s.elses {
		chain << Branch{e.cond_expr, e.row, '${row_id}e${k}_'}
	}
	for br in chain {
		c.emit_template(mut b, br.id, br.row, sc)!
		c.emit_view(mut b, br.id, br.row, sc)!
	}

	mut pick := []string{}
	for n, br in chain {
		if br.cond == '' {
			pick << 'return ${n}'
		} else {
			// through a variable: V takes no `match` or `if` expression as an
			// if's condition
			holds := sc.name('holds${n}')
			pick << '${holds} := ${c.qualify(br.cond, true, sc)}'
			pick << 'if ${holds} {\n\t\treturn ${n}\n\t}'
		}
	}
	if chain.last().cond != '' {
		pick << 'return -1'
	}
	c.emit_fn(mut b, sc, '${lower}_${id}slot${i}_pick', '(ctxp voidptr) int', pick.join('\n\t'))

	calls := chain.map('${lower}_${it.id}view${sc.params()}(ctxp)') // each builds a branch's view
	branch := if calls.len > 1 { 'branch' } else { '_' }
	b.write_string('fn ${lower}_${id}slot${i}_build${sc.params()}(ctxp voidptr, ${branch} int) runtime.View {\n')
	if calls.len == 1 {
		b.write_string('\treturn ${calls[0]}\n')
	} else {
		b.write_string('\treturn match branch {\n')
		for n, call in calls {
			b.write_string('\t\t${if n < calls.len - 1 { n.str() } else { 'else' }} { ${call} }\n')
		}
		b.write_string('\t}\n')
	}
	b.write_string('}\n\n')
}

// emit_list writes what the @for at slot `i` of template `id` binds to: the row's
// template and the fn that builds its view, then `read`, which evaluates the source
// where the list is, and `rows`, which takes the items (and their keys) to the
// runtime.
//
// `rows` is where the items get their type: the one the logic file declares, or else
// a type parameter that V finds out from the call in `read`. That call cannot spell
// the parameter, so it cannot spell those of the loops around it either: it passes
// their rows, only for V to find those out too.
fn (c &Component) emit_list(mut b strings.Builder, id string, i int, s slots.SlotDesc, sc Scope) ! {
	lower := c.name.to_lower()
	source := c.source_of(s.source_expr, sc)!
	inner := c.inside(sc, s.item_name, s.index_name, source)!
	loop := inner.loops.last()
	row_id := '${id}r${i}_'
	c.emit_template(mut b, row_id, s.row, inner)!
	c.emit_view(mut b, row_id, s.row, inner)!

	slot := '${lower}_${id}slot${i}'
	mut outer := []Loop{}
	if loop.free {
		outer = sc.loops.filter(it.free)
	}
	call := '${slot}_rows' + if loop.free { '' } else { inner.params() }
	mut list := sc.name('list')
	// through a variable, as in piece: from the argument, V takes `[a.get(), b.get()]` for
	// something else than an array of what they hold
	from := inner.name('from')
	args := ['ctxp', list, ...outer.map(it.row), from]
	c.emit_fn(mut b, sc, '${slot}_read', '(ctxp voidptr, ${list} voidptr)', '${from} := ${source.items}\n\t${call}(${args.join(', ')})')

	list = inner.name('list')
	items := inner.name('items')
	mut body := []string{}
	if s.key_expr != '' {
		key := c.qualify(s.key_expr, true, inner)
		names := bind.tokens(key).filter(it.kind == .ident).map(it.text)
		n := if s.index_name == '' { inner.name('n') } else { s.index_name }
		// not `for n in 0 .. x`, which V refuses in a module that has a constant `n`
		body << 'for ${n} := 0; ${n} < ${items}.len; ${n}++ {'
		if s.item_name in names {
			body << '\tmut ${s.item_name} := ${items}[${n}]'
		}
		body << '\t${inner.name('key')} := ${key}'
		body << '\truntime.add_key(${list}, ${inner.name('key')})'
		body << '}'
	}
	body << 'runtime.patch_list[${loop.typ}](${list}, ${items}, ${lower}_${row_id}view${inner.params()})'
	locals := c.locals(inner, body.join('\n'), 1)
	ctxp := if locals.len > 0 { 'ctxp' } else { '_' }
	params := ['${ctxp} voidptr', '${list} voidptr', ...outer.map('_ &runtime.ForRow[${it.typ}]'),
		'${items} []${loop.typ}']
	b.write_string('fn ${slot}_rows${inner.params()}(${params.join(', ')}) {\n')
	for l in [...locals, ...body] {
		b.write_string('\t${l}\n')
	}
	b.write_string('}\n\n')
}

// set_from_text writes the statement that sets the signal `target` to what the text `v`
// of a form field means for it (runtime.typed).
fn (c &Component) set_from_text(target string, v string, sc Scope) string {
	now := c.qualify(target + '.peek', false, sc) + '()'
	return c.qualify(target + '.set', false, sc) + '(runtime.typed(${now}, ${v}))'
}

// text_value writes the statements that return a text slot's value: its literal
// parts and the `runtime.to_str` of each interpolated expression, concatenated.
fn (c &Component) text_value(s slots.SlotDesc, sc Scope) string {
	mut lines := []string{}
	mut pieces := []string{}
	for part in s.parts {
		if part.is_expr {
			pieces << c.piece(c.qualify(part.text, true, sc), sc, mut lines)
		} else if part.text != '' {
			pieces << "'${esc(part.text)}'"
		}
	}
	lines << 'return ' + if pieces.len > 0 { pieces.join(' + ') } else { "''" }
	return lines.join('\n\t')
}

// string_value writes the statements that return `value`, V code, as a string.
fn (c &Component) string_value(value string, sc Scope) string {
	mut lines := []string{}
	lines << 'return ' + c.piece(value, sc, mut lines)
	return lines.join('\n\t')
}

// piece is `value` as a string.
fn (c &Component) piece(value string, sc Scope, mut lines []string) string {
	return 'runtime.to_str(' + c.argument(value, sc, mut lines) + ')'
}

// argument is `value` as the argument of a generic fn. Unless it is a plain name or call, it
// goes through a variable, whose definition is added to `lines`: V takes `price.get() * 2`
// there for an int whatever the signal holds, and refuses an index like `item.attrs['id']`
// where the type of the item is a type parameter.
fn (c &Component) argument(value string, sc Scope, mut lines []string) string {
	is_plain := value.bytes().all(it.is_alnum() || it in [`_`, `.`, `(`, `)`])
	if is_plain && sc.params() == '' {
		return value
	}
	name := sc.name('value${lines.len}')
	lines << '${name} := ${value}'
	return name
}

// qualify rewrites a template expression's free identifiers into receiver-scoped
// V. A signal field is the Signal (`recv.name`) only where its own API follows
// (`name.set(…)`, `.update`, `.get`, `.peek`) or it is passed as `mut name` or
// `&name`, and its value (`recv.name.get()`) everywhere else; so is a prop. A computed method is
// called in a value context (`{{ doubled }}` → `recv.doubled()`) and stays a method
// value in a handler; inside `${}` it is always a value. A plain field becomes
// `recv.name`, and anything else is left as is: a variable of a @for around the
// expression (also one named like a field), or an external. It works on bind.tokens,
// so member tails and literals pass through untouched. A member named like a V
// keyword (`type`, `go`, `match`) is qualified too, except where V reads the name as
// syntax (see bind.soft_keyword_is_syntax).
fn (c &Component) qualify(expr string, value_ctx bool, sc Scope) string {
	recv := sc.recv
	toks := bind.tokens(bind.code(expr))
	mut out := strings.new_builder(expr.len + 16)
	mut interp := 0 // depth of the `${…}` we are in
	for i, t in toks {
		if t.kind == .interp {
			interp += if t.text == '}' { -1 } else { 1 }
		}
		is_ref := (t.kind == .ident && !bind.is_element(toks, i))
			|| (t.kind == .keyword && t.text !in ['true', 'false', 'none'] && c.resolves_ref(t.text)
				&& !(bind.is_soft_keyword(t.text) && bind.soft_keyword_is_syntax(toks, i)))
		if !is_ref {
			if t.kind == .member && (t.text == 'type' || bind.is_keyword(t.text)) {
				out.write_string('@') // a field that is `@type` in its struct
			}
			out.write_string(t.text)
			continue
		}
		name := t.text
		field := c.field(name) or { Field{} }
		if name == bind.event_name {
			out.write_string(sc.name('event'))
		} else if sc.loop_of(name) != none {
			out.write_string(name)
		} else if c.is_cell(name) {
			itself := next_is_signal_api(toks, i) || prev_is_mut_or_ref(toks, i)
			out.write_string('${recv}.${field.in_v}' + if itself { '' } else { '.get()' })
		} else if c.has_method(name) && !c.is_field(name) {
			if (value_ctx || interp > 0) && !bind.next_is_call(toks, i) {
				out.write_string('${recv}.${name}()')
			} else {
				out.write_string('${recv}.${name}')
			}
		} else if c.is_field(name) {
			out.write_string('${recv}.${field.in_v}')
		} else {
			out.write_string(name) // external symbol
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

// recv is what the generated code calls the component: the receiver of view(), and a
// helper's name for it unless a loop variable has that name (see scope_of).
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
// copy, reused cross-chunk); used by a single route → route-local.
pub fn decide_hoist(input HoistInput) HoistDecision {
	if input.used_by_routes.len >= 2 {
		return .core
	}
	return .route_local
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
		.flag { 'flag' }
		.value { 'value' }
		.event { 'event' }
		.bind { 'bind' }
		.cond { 'cond' }
		.list { 'list' }
		.toggle { 'toggle' }
		.classes { 'classes' }
		.child { 'child' }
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
		exprs << s.child.props.map(it.expr)
		exprs << s.child.events.map(it.handler_expr)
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
