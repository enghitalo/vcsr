// Scopes: what the names in a template mean where they are written. A template sits
// in the component, and a row's template also in the @for blocks around it, whose
// variables it can use.
//
// The helpers codegen writes for a template are top-level fns that take one
// `voidptr`: the component, or, inside a @for, the runtime.ForRow of the innermost
// one, which leads to the row around it and in the end to the component.
module component

import vcsr.lexer

// Loop is a @for around a template.
struct Loop {
	item  string // what the template calls the item…
	index string // …and its index ('' for one it does not ask for)
	typ   string // the type of the items, or the type parameter that stands for it
	free  bool   // it is a type parameter: V finds the type out from the source
	holds string // the type of the items as far as vcsr knows it, also if it is free
	row   string // what a helper calls the loop's row
}

struct Scope {
	loops []Loop   // outermost first
	recv  string   // what a helper calls the component
	taken []string // the names a helper cannot give to anything else
}

// free_types are the names of type parameters, one for each loop that needs one.
const free_types = ['T', 'U', 'W', 'X', 'Y', 'Z', 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H']

// scope_of is the scope inside `loops`. What the generated code names itself (the
// component, the rows) keeps clear of the names the template gave, and of the module's,
// which V gives to no variable.
fn (c &Component) scope_of(loops []Loop) Scope {
	mut taken := [c.mod]
	for l in loops {
		taken << [l.item, l.index]
	}
	recv := unused(c.recv(), taken)
	taken << recv
	mut named := []Loop{}
	for k, l in loops {
		row := unused(if k == 0 { 'row' } else { 'row${k + 1}' }, taken)
		taken << row
		named << Loop{
			...l
			row: row
		}
	}
	return Scope{
		loops: named
		recv:  recv
		taken: taken
	}
}

// inside is the scope of the rows of a @for in `sc` of `source`.
fn (c &Component) inside(sc Scope, item string, index string, source Source) !Scope {
	used := sc.loops.filter(it.free).len
	if source.typ == '' && used == free_types.len {
		return error('too many @for inside one another')
	}
	mut loops := sc.loops.clone()
	loops << Loop{
		item:  item
		index: index
		typ:   if source.typ == '' { free_types[used] } else { source.typ }
		free:  source.typ == ''
		holds: source.item
	}
	return c.scope_of(loops)
}

fn unused(name string, taken []string) string {
	return if name in taken { unused(name + '_', taken) } else { name }
}

// name is `base`, or a variation of it that means nothing yet in this scope.
fn (sc Scope) name(base string) string {
	return unused(base, sc.taken)
}

// loop_of is the loop that `name` is a variable of: the innermost one, if several
// have it.
fn (sc Scope) loop_of(name string) ?Loop {
	for k := sc.loops.len - 1; k >= 0; k-- {
		if name != '' && (name == sc.loops[k].item || name == sc.loops[k].index) {
			return sc.loops[k]
		}
	}
	return none
}

// params is the type parameters of a helper in this scope: `[T, U]`, or ''.
fn (sc Scope) params() string {
	types := sc.loops.filter(it.free).map(it.typ)
	return if types.len > 0 { '[' + types.join(', ') + ']' } else { '' }
}

// locals writes the definitions `body`, the V code of a helper, needs: the
// component and the loop variables it names, and the rows that lead to them from
// `ctxp`. `given` is how many of the innermost loops the helper sees to itself.
fn (c &Component) locals(sc Scope, body string, given int) []string {
	names := lexer.tokens(body).filter(it.kind == .ident).map(it.text)
	loops := sc.loops[..sc.loops.len - given]
	mut vars := []string{}
	mut far := loops.len // the outermost loop it has to reach
	for k, l in loops {
		mine := l.row in names
		mut used := mine
		for v in [l.item, l.index] {
			if v in names {
				if owner := sc.loop_of(v) {
					if owner.row == l.row {
						used = true
						vars << if v == l.item {
							'mut ${v} := ${l.row}.item.get()'
						} else {
							'${v} := ${l.row}.index.get()'
						}
					}
				}
			}
		}
		if used && k < far {
			far = k
		}
	}
	if sc.recv in names {
		far = 0
	}
	mut out := []string{}
	mut from := 'ctxp'
	for k := loops.len - 1; k >= far; k-- {
		out << 'mut ${loops[k].row} := unsafe { &runtime.ForRow[${loops[k].typ}](${from}) }'
		from = '${loops[k].row}.ctx'
	}
	if sc.recv in names {
		out << 'mut ${sc.recv} := unsafe { &${c.name}(${from}) }'
	}
	out << vars
	return out
}
