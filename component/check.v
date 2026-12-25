// What the types in the logic file say about a template: a @bind needs a signal, a
// condition true or false, and a handler the arguments of its method. V would say it too,
// but of the generated file; here the error is of the template. Where vcsr cannot tell a
// type (see types.v), it is left to V.
module component

import vcsr.ast
import vcsr.lexer

// check_bind checks that a @bind has a signal, and one that holds what its field gives.
fn (c &Component) check_bind(node ast.Node, target string, sc Scope) ! {
	name := lexer.code(target)
	toks := lexer.tokens(name).filter(it.kind != .space)
	typ := if toks.len == 1 && sc.loop_of(name) == none && c.is_field(name) {
		c.types.fields['${c.name}.${name}']
	} else {
		c.path_type(toks, sc)
	}
	if typ == '' {
		return
	}
	at := '@bind="${name}"'
	kind, held := kind_of(typ)
	if typ in ['!', '?'] {
		return c.wrong(node.pos, '${at}: `${name}` gives nothing, and a field writes to a signal')
	}
	if kind == .prop {
		return c.wrong(node.pos, '${at}: a component does not write its props. A field that it writes too is a &vcsr.Signal[${held}]')
	}
	if kind != .signal {
		return c.wrong(node.pos, '${at}: `${name}` has type ${typ}, and a field writes to a signal, a &vcsr.Signal[${typ}]')
	}
	real := c.types.real(held)
	if family(real) == '' && real !in c.types.enums && c.types.knows(real) {
		return c.wrong(node.pos, '${at}: the signal holds a ${held}, and a field gives a text, a number, a bool or an enum')
	}
	is_checkbox := node.attrs.any(it.name.to_lower() == 'type' && it.value.to_lower() == 'checkbox')
	if is_checkbox && real != 'bool' && c.types.knows(real) {
		return c.wrong(node.pos, '${at}: a checkbox is on or off, and the signal holds a ${held}: it takes a &vcsr.Signal[bool]')
	}
}

// check_value checks an expression that the page shows: `what` is an attribute, or '' for a
// text. A signal of the component is what it holds there, but one that is in something else
// (`task.done`) would be a text about the signal.
fn (c &Component) check_value(node ast.Node, what string, expr string, sc Scope) ! {
	c.check_expr(node, expr, sc, false)!
	code := lexer.code(expr)
	kind, _ := kind_of(c.path_type(lexer.tokens(code).filter(it.kind != .space), sc))
	if kind in [.signal, .prop] {
		at := if what == '' { '{{ ${code} }}' } else { '${what}="${code}"' }
		return c.wrong(node.pos, '${at}: this is a ${kind}, and what it holds is ${code}.get()')
	}
}

// check_condition checks an expression that says whether something is there: `what` is an
// @if, a class:name or a boolean attribute.
fn (c &Component) check_condition(node ast.Node, what string, expr string, sc Scope) ! {
	c.check_expr(node, expr, sc, false)!
	code := lexer.code(expr)
	toks := lexer.tokens(code).filter(it.kind != .space)
	not := toks[0].text == '!'
	if not && toks.len == 1 {
		return c.wrong(node.pos, '${what}="!": there is nothing after the !')
	}
	typ := c.path_type(if not { toks[1..] } else { toks }, sc)
	if typ != '' && c.types.real(typ) != 'bool' && c.types.knows(typ) {
		return c.wrong(node.pos, '${what}="${code}": this is true or false, and `${code.trim_left('! ')}` has type ${typ}')
	}
}

// check_handler checks that a handler which is only the name of a method can be called so.
fn (c &Component) check_handler(node ast.Node, ev ast.EventBinding, sc Scope) ! {
	name := lexer.code(ev.handler_expr)
	if sc.loop_of(name) != none {
		return c.wrong(node.pos, '`${name}` is a variable of a @for, and not a handler')
	}
	at := '@${ev.name}="${name}"'
	if !name.is_identifier() {
		toks := lexer.tokens(name)
		if toks.len > 1 && toks.all(it.kind in [.ident, .member] || it.text == '.') {
			return c.wrong(node.pos, '${at}: this only names a method, and runs nothing: write ${name}(…)')
		}
		return
	}
	if c.kind_of_field(name) or { FieldKind.plain } == .event {
		value := if c.types.fields['${c.name}.${name}'] == 'vcsr.Emitter' { '' } else { '\$event' }
		return c.wrong(node.pos, '${at}: `${name}` is an event of ${c.name}, which ${name}.emit(${value}) sends')
	}
	if !c.has_method(name) {
		return c.wrong(node.pos, '${at}: `${name}` is not a method of ${c.name}, so nothing would run')
	}
	takes := c.types.takes['${c.name}.${name}']
	if takes > 0 {
		what := if takes == 1 { 'an argument' } else { '${takes} arguments' }
		like := if takes == 1 { '$event' } else { '…' }
		return c.wrong(node.pos, '${at}: `${name}` takes ${what}: write what it gets, as in ${name}(${like})')
	}
}

// path_type is the type of an expression that is only a name and what follows it, or ''
// for one with an operator, or whose type vcsr cannot tell.
fn (c &Component) path_type(toks []lexer.Token, sc Scope) string {
	return if is_path(toks) { c.type_of(toks, sc) } else { '' }
}

// is_path reports whether an expression is only a name, or a literal, and what follows it.
fn is_path(toks []lexer.Token) bool {
	mut depth := 0
	for t in toks {
		if t.kind == .punct && t.text in ['(', '[', '{'] {
			depth++
		} else if t.kind == .punct && t.text in [')', ']', '}'] {
			depth--
		} else if depth == 0 && ((t.kind == .punct && t.text != '.') || t.kind == .keyword) {
			return false
		}
	}
	return true
}
