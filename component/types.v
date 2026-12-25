// Types, as far as the generated code has to name them: that of a list's items, which
// the helpers of a @for's rows read from a runtime.ForRow of that type, and those of what a
// child component is given (see child.v).
//
// The logic file usually says what the items are: the source is a field, a signal, a
// method, a range, or a member of one of them whose struct the file declares. Where vcsr
// cannot tell (the struct is in another file, or the expression is a longer one), it
// leaves the type to V (see Loop.free).
module component

import vcsr.lexer

// Source is a @for source in the generated code.
struct Source {
	items string // the V expression that gives the items
	typ   string // their type, or '' if the generated code cannot name it
	item  string // their type, or '' if vcsr cannot tell
}

// source_of resolves the @for source `expr` of a template in scope `sc`.
fn (c &Component) source_of(expr string, sc Scope) !Source {
	toks := lexer.tokens(expr)
	bare := toks.filter(it.kind != .space)
	written := expr.trim_space()
	k := range_at(toks)
	if k >= 0 { // `0..n` is no value in V, so the runtime makes its numbers
		lo := c.qualify(toks[..k].map(it.text).join(''), true, sc)
		hi := c.qualify(toks[k + 2..].map(it.text).join(''), true, sc)
		if lo == '' || hi == '' {
			return error('`${written}` is not a range: it needs both ends, like 0..n')
		}
		return Source{'runtime.range(int(${lo}), int(${hi}))', 'int', 'int'}
	}
	items := c.qualify(expr, true, sc)
	typ := c.type_of(bare, sc)
	kind, _ := kind_of(typ)
	if kind in [.signal, .prop] {
		return error('`${written}` is a ${kind}, and the rows of a @for come from what it holds: ${written}.get()')
	}
	real := c.types.real(typ)
	if real.starts_with('map[') || lexer.is_soft_keyword(real) {
		return error('`${written}` has type ${typ}, and the rows of a @for come from an array, or from a range like 0..n')
	}
	item := element(typ)
	fixed := typ.starts_with('[') && !typ.starts_with('[]') // an array to V is a slice of it
	all := if fixed { items + '[..]' } else { items }
	return Source{
		// V copies a slice that goes to a variable, if the code does not say otherwise
		items: if fixed || is_slice(bare) { 'unsafe { ${all} }' } else { all }
		typ:   if is_own(item) { item } else { '' }
		item:  item
	}
}

// is_slice reports whether an expression is a part of an array: `items[1..]`.
fn is_slice(toks []lexer.Token) bool {
	for k in 1 .. toks.len {
		if toks[k].text == '[' && after_call(toks, k) == toks.len {
			return range_at(toks[k + 1..]) >= 0
		}
	}
	return false
}

// is_own reports whether `typ` is a plain name, or arrays, maps and pointers of one, and
// that name is not one of another module, which the generated file would have to import.
fn is_own(typ string) bool {
	return lexer.tokens(typ).all(it.kind != .punct || it.text in ['[', ']', '&'])
}

// range_at is where the `..` of a range (`0..n`) is, or -1 for any other expression.
fn range_at(toks []lexer.Token) int {
	mut depth := 0
	for k in 0 .. toks.len {
		if toks[k].kind != .punct {
			continue
		}
		if toks[k].text in ['(', '[', '{'] {
			depth++
		} else if toks[k].text in [')', ']', '}'] {
			depth--
		} else if depth == 0 && toks[k].text == '.' && k + 1 < toks.len && toks[k + 1].text == '.' {
			return k
		}
	}
	return -1
}

// type_of is the type of an expression that is a name and what follows it: members,
// calls, slices (`post.tags`, `open()`, `items.filter(!it.done)`, `rows[1..]`), or
// '' for any other.
fn (c &Component) type_of(toks []lexer.Token, sc Scope) string {
	if toks.len == 0 {
		return ''
	}
	mut k := 1
	mut typ := ''
	name := toks[0].text
	if toks[0].kind == .number {
		typ = if name.contains('.') { 'f64' } else { 'int' }
	} else if toks[0].kind == .str {
		typ = 'string'
	} else if l := sc.loop_of(name) {
		typ = if name == l.item { l.holds } else { 'int' }
	} else if c.is_field(name) {
		typ = c.types.fields['${c.name}.${name}']
		if value_type(typ) != '' && !next_is_signal_api(toks, 0) {
			typ = value_type(typ)
		}
	} else if c.has_method(name) {
		typ = c.types.returns['${c.name}.${name}']
		if lexer.next_is_call(toks, 0) {
			k = after_call(toks, 1)
		}
	}
	for k < toks.len && typ != '' {
		if toks[k].text == '.' && k + 1 < toks.len {
			called := lexer.next_is_call(toks, k + 1)
			typ = c.member_type(typ.trim_left('&'), toks[k + 1].text, called)
			k = if called { after_call(toks, k + 2) } else { k + 2 }
		} else if toks[k].text == '[' {
			end := after_call(toks, k)
			if range_at(toks[k + 1..end - 1]) < 0 {
				typ = element(typ)
			}
			k = end
		} else if toks[k].text in ['+', '-', '*', '/', '%'] {
			return typ // that of a sum is the one of its parts
		} else {
			return ''
		}
	}
	return typ
}

// member_type is the type of `.name` (or `.name(…)`) on a value of type `typ`.
fn (c &Component) member_type(typ string, name string, called bool) string {
	if !called {
		real := c.types.real(typ)
		if name in ['len', 'cap'] && (real == 'string' || real.starts_with('[')
			|| real.starts_with('map[')) {
			return 'int'
		}
		return c.types.fields['${typ}.${name}']
	}
	if value_type(typ) != '' && name in ['get', 'peek'] {
		return value_type(typ)
	}
	if typ.starts_with('[]') && name in ['filter', 'sorted', 'reverse', 'clone'] {
		return typ
	}
	return c.types.returns['${typ}.${name}']
}

// after_call is the index past the bracket that closes the one at toks[at].
fn after_call(toks []lexer.Token, at int) int {
	mut depth := 0
	for k in at .. toks.len {
		if toks[k].kind != .punct {
			continue
		}
		if toks[k].text in ['(', '[', '{'] {
			depth++
		} else if toks[k].text in [')', ']', '}'] {
			depth--
			if depth == 0 {
				return k + 1
			}
		}
	}
	return toks.len
}

// element is the type of the elements of an array (`[]int`, `[3]int`), or '' for any
// other type.
fn element(typ string) string {
	return if typ.starts_with('[') { typ.all_after(']').trim_space() } else { '' }
}

// value_type is the type of the value in a signal or a prop (`&vcsr.Signal[[]Item]` →
// `[]Item`), or '' for any other type.
fn value_type(typ string) string {
	kind, value := kind_of(typ)
	return if kind in [.signal, .prop] { value } else { '' }
}

// kind_of is what a field of the type `decl` is for a template, and the type it sees
// (see Field).
fn kind_of(decl string) (FieldKind, string) {
	t := decl.trim_left('& ')
	if t == 'vcsr.Emitter' {
		return FieldKind.event, ''
	}
	kind := match t.all_before('[') {
		'vcsr.Signal' { FieldKind.signal }
		'vcsr.Prop' { FieldKind.prop }
		'vcsr.EmitterOf' { FieldKind.event }
		else { return FieldKind.plain, decl }
	}
	open := t.index_u8(`[`)
	if open < 0 {
		return FieldKind.plain, decl // read_logic says that something is missing
	}
	return kind, t[open + 1..closing(t, open)].trim_space()
}
