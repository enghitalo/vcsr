// Child components: what a tag like
//
//	<Stars label="Quality" :value="track.stars" @rated="rate(track.id, $event)" />
//
// gives to the component it names, by the fields of its struct (see ../prop.v):
//
//	a vcsr.Prop[T]             follows the expression
//	a &vcsr.Signal[T]          is the signal of the one who uses it: both write it
//	a vcsr.Emitter(Of[T])      runs the handler
//	any other type             is given once, so by something that does not change
//
// The generated code makes the child's struct with that and asks it for its view(). Each
// expression is a top-level fn, as for the slots of a template.
module component

import strconv
import strings
import vcsr.ast
import vcsr.lexer
import vcsr.parser
import vcsr.slots

// emit_child writes `<slot>_view`, the fn that makes the child component that `node`
// names and builds its view, after a helper for each expression it follows and each
// handler it runs.
fn (c &Component) emit_child(mut b strings.Builder, slot string, node ast.Node, sc Scope) ! {
	child := c.known[node.tag] or {
		why := if node.tag == routes_name { ': it comes from the routes in app.json' } else { '' }
		return c.wrong(node.pos, 'there is no component ${node.tag} beside ${c.name}${why}')
	}
	tag := '<${node.tag}>'
	if node.binding != none || node.class_bindings.len > 0 {
		return c.wrong(node.pos, '@bind and class:name are for HTML elements, and ${tag} is a component')
	}
	if node.children.any(it.kind != .comment && !(it.kind == .text && it.text.trim_space() == '')) {
		return c.wrong(node.pos, '${tag} is given content, and a component has no place for it yet')
	}
	of := sc.params()
	mut given := map[string]string{} // the value of each field
	for p in node.props {
		f := child.given_field(p.name, given) or { return c.wrong(node.pos, '${tag} ${err.msg()}') }
		typ := spelled(f.typ)
		value := if p.bound { '' } else { literal(f.typ, p.value) or { '' } }
		if f.kind == .event {
			return c.wrong(node.pos, '`${f.name}` of ${tag} is an event: write @${f.name}="…"')
		} else if !p.bound && (value == '' || f.kind == .signal) {
			wants := if f.kind == .prop { f.typ } else { f.decl }
			return c.wrong(node.pos, '"${p.value}" is no ${wants}, which `${f.name}` of ${tag} takes. An expression goes in :${f.name}="…"')
		} else if !p.bound {
			given[f.name] = if f.kind == .prop { 'vcsr.prop[${typ}](${value})' } else { value }
		} else if has_no_room(child.types.real(f.typ), p.expr) {
			return c.wrong(node.pos, '${lexer.code(p.expr)} is no ${f.typ}, which `${f.name}` of ${tag} takes')
		} else if f.kind == .prop {
			helper := '${slot}_prop_${f.name}'
			now := c.signal_itself(p.expr, f.typ, sc) or {
				c.check_given(node, p, f, child, sc)!
				c.qualify(p.expr, true, sc)
			}
			c.emit_fn(mut b, sc, helper, '(ctxp voidptr) ${typ}', 'return ${now}')
			given[f.name] = 'vcsr.prop_ctx[${typ}](ctxp, ${helper}${of})'
		} else {
			given[f.name] = c.signal_itself(p.expr, f.decl, sc) or {
				c.check_given(node, p, f, child, sc)!
				if name := c.can_change(p.expr, sc) {
					return c.wrong(node.pos, '`${f.name}` of ${tag} is given once, and `${name}` can change: make it a vcsr.Prop[${f.decl}], which follows it')
				}
				c.qualify(p.expr, true, sc)
			}
		}
	}
	for ev in node.events {
		f := child.given_field(ev.name, given) or { return c.wrong(node.pos, '${tag} ${err.msg()}') }
		if f.kind != .event {
			return c.wrong(node.pos, '`${f.name}` of ${tag} is not an event: write :${f.name}="…"')
		}
		helper := '${slot}_on_${f.name}'
		call := c.handler(ev.handler_expr, sc)
		if f.typ == '' {
			if asks_event(ev.handler_expr) {
				return c.wrong(node.pos, '@${f.name} of ${tag} brings no value, so it has no \$event')
			}
			c.emit_fn(mut b, sc, helper, '(ctxp voidptr)', call)
			given[f.name] = 'vcsr.emitter_ctx(ctxp, ${helper}${of})'
			continue
		}
		typ := spelled(f.typ)
		value := if asks_event(ev.handler_expr) { sc.name('event') } else { '_' }
		c.emit_fn(mut b, sc, helper, '(ctxp voidptr, ${value} ${typ})', call)
		given[f.name] = 'vcsr.emitter_of_ctx[${typ}](ctxp, ${helper}${of})'
	}
	for f in child.fields {
		if f.required && f.name !in given {
			return c.wrong(node.pos, '${tag} needs `${f.name}`')
		}
	}

	made := sc.name('child')
	mut body := 'mut ${made} := &${child.name}{'
	for f in child.fields.filter(it.name in given) {
		body += '\n\t\t${f.in_v}: ${given[f.name]}'
	}
	body += if given.len > 0 { '\n\t}' } else { '}' }
	body += '\n\treturn ${made}.view()'
	c.emit_fn_that_reads(mut b, sc, '${slot}_view', '(ctxp voidptr) runtime.View', body,
		given.values().join('\n'))
}

// given_field is the field that a tag gives by `name`, unless it is among those it has
// `given`.
fn (l &Logic) given_field(name string, given map[string]string) !Field {
	if name in given {
		return error('is given `${name}` twice')
	}
	return l.field(name) or {
		has := l.fields.map(if it.kind == .event { '@${it.name}' } else { it.name })
		return error('has no `${name}`' + if has.len > 0 { ', but ${has.join(', ')}' } else { '' })
	}
}

// check_given checks that the expression of the prop `p` can be what the field `f` of
// `child` takes, as far as vcsr knows the types: it tells a signal from a value, and a
// text, a number and a bool from one another. The rest is V's to say.
fn (c &Component) check_given(node ast.Node, p ast.Prop, f Field, child Logic, sc Scope) ! {
	said := lexer.code(p.expr)
	toks := lexer.tokens(said).filter(it.kind != .space)
	typ := c.path_type(toks, sc)
	kind, _ := kind_of(typ)
	takes := if f.kind == .prop { f.typ } else { f.decl }
	wants, _ := kind_of(takes)
	if wants == .signal {
		if kind != .signal && (typ != '' || !is_path(toks)) {
			own := c.field(said) or { Field{} }
			what := if own.kind == .signal && sc.loop_of(said) == none { own.decl } else { 'value' }
			return c.wrong(node.pos, '`${f.name}` of <${child.name}> takes a signal, a ${takes}, and `${said}` is a ${what}')
		}
		return
	}
	if kind == .signal {
		return c.wrong(node.pos, '`${said}` is a signal, and `${f.name}` of <${child.name}> takes what it holds: ${said}.get()')
	}
	has, want := family(c.types.real(typ)), family(child.types.real(takes))
	if has != '' && want != '' && has != want {
		return c.wrong(node.pos, '`${said}` has type ${typ}, and `${f.name}` of <${child.name}> has type ${takes}')
	}
}

// family is what V turns a value of type `typ` into by itself: another number, for one. It
// is '' for a type that vcsr knows nothing of.
fn family(typ string) string {
	return match true {
		typ in ['string', 'bool'] { typ }
		typ in integer_bits || typ in ['f32', 'f64'] { 'number' }
		else { '' }
	}
}

// integer_bits are the integer types, with their size (in wasm, for those that depend).
const integer_bits = {
	'int':   32
	'i8':    8
	'i16':   16
	'i32':   32
	'i64':   64
	'isize': 32
	'u8':    8
	'byte':  8
	'u16':   16
	'u32':   32
	'uint':  32
	'u64':   64
	'usize': 32
}

// is_in_range reports whether an integer type has room for a number, given its digits.
fn is_in_range(typ string, digits string, negative bool) bool {
	n := strconv.parse_uint(digits, 10, 64) or { return false }
	bits := integer_bits[typ]
	if typ[0] == `u` || typ == 'byte' {
		return bits == 64 || n >> bits == 0
	}
	most := u64(1) << (bits - 1)
	return n < most || (negative && n == most)
}

// signal_itself is the signal that `expr` names, if that is what a field of type `typ`
// takes: `:count="n"`, for a &vcsr.Signal[int].
fn (c &Component) signal_itself(expr string, typ string, sc Scope) ?string {
	name := lexer.code(expr)
	kind, held := kind_of(typ)
	if kind != .signal || sc.loop_of(name) != none {
		return none
	}
	f := c.field(name)?
	if f.kind != .signal || (family(f.typ) != family(held) && family(f.typ) != '' && family(held) != '') {
		return none
	}
	return '${sc.recv}.${f.in_v}'
}

// can_change is a name in `expr` whose value may be another one later: that of a signal,
// a prop, a loop variable, or a method, which may read one.
fn (c &Component) can_change(expr string, sc Scope) ?string {
	for name in lexer.free_idents(expr) {
		if sc.loop_of(name) != none || (c.kind_of_field(name) or { FieldKind.signal }) != .plain {
			return name
		}
	}
	return none
}

// literal is the V literal of type `typ` that a static prop, `max="5"`, says, or none if
// it says none.
fn literal(typ string, said string) ?string {
	text := parser.decode_attr_entities(said)
	match typ {
		'string' {
			return "'${esc(text)}'"
		}
		'bool' { // as in HTML, `readonly` alone is on
			return if text in ['', 'true'] {
				'true'
			} else if text == 'false' {
				'false'
			} else {
				none
			}
		}
		else {
			if family(typ) != 'number' {
				return none
			}
			mut toks := lexer.tokens(text.trim_space())
			negative := toks.len == 2 && toks[0].text == '-' && typ[0] != `u`
			if negative {
				toks.delete(0)
			}
			if toks.len != 1 || toks[0].kind != .number {
				return none
			}
			if typ[0] != `f` && !is_in_range(typ, toks[0].text, negative) {
				return none
			}
			return text.trim_space()
		}
	}
}

// has_no_room reports whether `expr` is a whole number that the integer type `typ` has no
// room for: V would only say so of the generated file, or cut it.
fn has_no_room(typ string, expr string) bool {
	mut digits := lexer.code(expr)
	negative := digits.starts_with('-')
	digits = digits.trim_left('- ')
	if typ !in integer_bits || digits == '' || !digits.bytes().all(it.is_digit()) {
		return false
	}
	return !is_in_range(typ, digits, negative)
}

// spelled is `typ`, whose names are in full, as a generated file writes it: `app.store.Post`
// is `mod_app_store.Post` there, because V takes no variable with the name of a module, and
// a template may call an item `store`.
fn spelled(typ string) string {
	return type_parts(typ).map(if it.contains('.') && !it.starts_with('vcsr.') {
		'${alias_of(it.all_before_last('.'))}.${it.all_after_last('.')}'
	} else {
		it
	}).join('')
}

fn alias_of(mod string) string {
	return 'mod_' + mod.replace('.', '_')
}

// props_asked_last are the props that an on_destroy() may ask for, its own or that of a
// component in this one: they are what they were before it leaves (see vcsr.Prop.get).
fn (c &Component) props_asked_last() []Field {
	if !c.has_method('on_destroy') && c.children.len == 0 {
		return []
	}
	return c.fields.filter(it.kind == .prop)
}

// imports lists what the generated file imports: the runtime, and for what the children
// are given, the module of props and events and those of their types.
fn (c &Component) imports() []string {
	mut mods := []string{}
	c.modules_of(c.tmpl, mut mods)
	if c.props_asked_last().len > 0 {
		mods << 'vcsr'
	}
	mut out := ['vcsr.runtime']
	if c.source != '' {
		out << 'vcsr.router'
	}
	for mod in mods {
		line := if mod == 'vcsr' { mod } else { '${mod} as ${alias_of(mod)}' }
		if line !in out {
			out << line
		}
	}
	out.sort()
	return out
}

fn (c &Component) modules_of(ct slots.CompiledTemplate, mut out []string) {
	for s in ct.slots {
		if s.kind == .child {
			child := c.known[s.child.tag] or { continue }
			mut names := s.child.props.map(it.name)
			names << s.child.events.map(it.name)
			for f in child.fields {
				if f.name in names && f.kind in [.prop, .event] {
					out << 'vcsr'
					out << type_parts(f.typ).filter(it.contains('.')).map(it.all_before_last('.'))
				}
			}
		}
		c.modules_of(s.row, mut out)
		for e in s.elses {
			c.modules_of(e.row, mut out)
		}
	}
}

// check_nesting refuses components that always hold themselves, by whatever way: such a
// view would never be done. Under an @if or a @for a component may (a tree does), but not as
// a page of the `Routes` in it, which would show the same page again.
pub fn check_nesting(comps []Component) ! {
	mut done := []string{}
	for c in comps {
		c.follow_nesting(comps, [c.name], mut done)!
	}
}

fn (c &Component) follow_nesting(comps []Component, way []string, mut done []string) ! {
	if c.name in done {
		return
	}
	is_routes := c.name == routes_name && c.source != ''
	held := if is_routes {
		c.children.map(ast.Node{ tag: it })
	} else {
		c.tmpl.slots.filter(it.kind == .child).map(it.child)
	}
	for node in held {
		tag := node.tag
		if tag in way {
			circle := way[way.index(tag)..].map('<${it}>')
			what := '${circle.join(' holds ')} holds <${tag}>, and so on without end'
			if '<${routes_name}>' in circle {
				return error('${what}: a page of the routes cannot have <${routes_name} /> in it')
			}
			return c.wrong(node.pos, '${what}: put one of them under an @if or a @for')
		}
		for next in comps.filter(it.name == tag) {
			mut on := way.clone()
			on << tag
			next.follow_nesting(comps, on, mut done)!
		}
	}
	done << c.name
}
