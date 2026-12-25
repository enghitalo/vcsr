// Reading a component's logic file, `name.v`: the component's struct (name, fields,
// methods), and what the file declares about its types, which codegen uses to name
// the type of a list's items (see types.v). It is a focused scan, not a V parser:
// enough to resolve template references and write receivers.
module component

import vcsr.lexer

// Logic is what vcsr reads from `name.v`: what a template of the component, or of one that
// uses it, can name.
pub struct Logic {
pub:
	name string
mut:
	mod     string // the module it is in
	fields  []Field
	methods []string
	types   Types
}

// Field is a field of the component's struct.
struct Field {
	name     string
	in_v     string // its name in V code, which is `@type` for one called like a keyword
	decl     string // its type as declared, with the names of other modules in full
	kind     FieldKind
	typ      string // the type a template sees: that of the value in a signal, a prop or an event
	required bool   // whoever uses the component has to give it
}

enum FieldKind {
	plain  // a value that vcsr does not follow
	signal // a &vcsr.Signal[T]
	prop   // a vcsr.Prop[T]
	event  // a vcsr.Emitter ('' as typ), or a vcsr.EmitterOf[T]
}

// Types is what the logic file says about types: that of each field and what each
// method returns, by `Struct.member`.
struct Types {
mut:
	fields  map[string]string
	returns map[string]string
	takes   map[string]int    // how many arguments each method takes
	aliases map[string]string // `type Names = []string`
	enums   []string
}

// real is what `typ` stands for, if it is another name of a type.
fn (t Types) real(typ string) string {
	mut out := typ
	for _ in 0 .. t.aliases.len {
		out = t.aliases[out] or { return out }
	}
	return out
}

// knows reports whether the file says what `typ` is: a type of V or a struct of the file, and
// not the name of something that is in another one, which may stand for any type.
fn (t Types) knows(typ string) bool {
	name := t.real(typ).trim_left('&?! ') // '' for a method that returns only a `!`
	is_of_v := name == '' || name.contains_any('[(') || (!name.contains('.') && !name[0].is_capital())
	return is_of_v || name in t.enums || t.fields.keys().any(it.starts_with('${name}.'))
}

// read_logic reads the logic file of a component.
pub fn read_logic(source string) !Logic {
	text := code_only(source)
	imports := parse_imports(text)
	at := find_word_from(text, 'struct', component_mark(text, imports))
	if at < 0 {
		return error('no @[vcsr.Component] struct found in logic file')
	}
	name, body := struct_at(text, at)!
	if text[at..].all_before('{').contains('[') {
		return error('${name} has type parameters, and a tag has no way to say them: give the component a type of its own')
	}
	mut logic := Logic{
		name:   name
		mod:    module_of(text)
		fields: parse_fields(body, imports)
	}
	for f in logic.fields {
		what := f.decl.trim_left('&')
		if what in ['vcsr.Signal', 'vcsr.Prop', 'vcsr.EmitterOf'] {
			return error('`${f.name}` of ${name} is a ${what} and does not say of what: ${what}[int], for one')
		}
	}
	for i := find_word_from(text, 'struct', 0); i >= 0; i = find_word_from(text, 'struct', i + 1) {
		owner, members := struct_at(text, i) or { continue }
		for f in parse_fields(members, imports) {
			logic.types.fields['${owner}.${f.name}'] = f.decl
		}
	}
	mut depth := 0 // brackets open at the start of a line: a field may be called `type`
	for line in text.split('\n') {
		words := line.trim_space().trim_string_left('pub ').fields()
		if depth == 0 && words.len > 3 && words[0] == 'type' && words[2] == '=' {
			logic.types.aliases[words[1]] = words[3..].join(' ')
		} else if depth == 0 && words.len > 1 && words[0] == 'enum' {
			logic.types.enums << words[1].trim_right('{')
		}
		depth += brackets_open(line)
	}
	for m in parse_methods(text) {
		logic.types.returns['${m.owner}.${m.name}'] = in_full(m.returns, imports)
		logic.types.takes['${m.owner}.${m.name}'] = m.takes
		if m.owner == name {
			logic.methods << m.name
		}
	}
	return logic
}

// field is the field called `name`.
fn (l &Logic) field(name string) ?Field {
	for f in l.fields {
		if f.name == name {
			return f
		}
	}
	return none
}

// struct_at reads the name and the body of the struct whose `struct` is at `at`.
fn struct_at(src string, at int) !(string, string) {
	mut j := at + 'struct'.len
	for j < src.len && lexer.is_space(src[j]) {
		j++
	}
	start := j
	for j < src.len && lexer.is_ident_part(src[j]) {
		j++
	}
	name := src[start..j]
	if name == '' {
		return error('struct keyword not followed by a name')
	}
	for j < src.len && src[j] != `{` {
		j++
	}
	if j >= src.len {
		return error('struct ${name} has no body')
	}
	return name, src[j + 1..closing(src, j)]
}

fn parse_fields(body string, imports []Import) []Field {
	mut out := []Field{}
	mut depth := 0 // brackets open at the start of a line: it goes on with a default value
	for raw in body.split('\n') {
		top := depth == 0
		depth += brackets_open(raw)
		line := raw.trim_space()
		// an access modifier (`mut:`, `pub mut:`, …) and an embedded struct (`Base`)
		// are one word, or end with a colon
		if !top || line.ends_with(':') || line.fields().len < 2 {
			continue
		}
		// `name type [= default] [@[attribute]]`
		written := line.fields()[0]
		name := written.trim_string_left('@')
		if !name.is_identifier() {
			continue
		}
		said := line[written.len..].all_before('@[')
		group := line[written.len + said.len..].trim_string_left('@')
		decl := in_full(said.all_before('=').trim_space(), imports)
		kind, typ := kind_of(decl)
		is_ref := decl.starts_with('&') || (kind == .prop && typ.starts_with('&'))
		out << Field{
			name:     name
			in_v:     written
			decl:     decl
			kind:     kind
			typ:      typ
			required: (is_ref && !said.contains('=')) || 'required' in attributes(group)
		}
	}
	return out
}

// brackets_open is how many brackets a line opens and does not close; less than 0 if it
// closes more than it opens.
fn brackets_open(line string) int {
	mut n := 0
	for c in line {
		if c in [`(`, `[`, `{`] {
			n++
		} else if c in [`)`, `]`, `}`] {
			n--
		}
	}
	return n
}

// Method is a method the logic file defines.
struct Method {
	owner   string // the type of its receiver
	name    string
	takes   int    // how many arguments
	returns string // the type it returns, or ''
}

fn parse_methods(src string) []Method {
	mut out := []Method{}
	for i := find_word_from(src, 'fn', 0); i >= 0; i = find_word_from(src, 'fn', i + 1) {
		mut j := i + 'fn'.len
		for j < src.len && lexer.is_space(src[j]) {
			j++
		}
		if j >= src.len || src[j] != `(` {
			continue // a free function
		}
		end := closing(src, j)
		if end == src.len {
			break
		}
		receiver := src[j + 1..end].fields() // `mut c Counter`
		j = end + 1
		for j < src.len && lexer.is_space(src[j]) {
			j++
		}
		start := j
		for j < src.len && lexer.is_ident_part(src[j]) {
			j++
		}
		name := src[start..j]
		if name == '' || receiver.len == 0 {
			continue
		}
		mut takes, mut returns := 0, ''
		if j < src.len && src[j] == `(` {
			last := closing(src, j)
			takes = items_in(src[j + 1..last])
			returns = src[last..].all_before('\n').all_before('{').trim_string_left(')').trim_space()
		}
		out << Method{
			owner:   receiver.last().trim_left('&')
			name:    name
			takes:   takes
			returns: returns
		}
	}
	return out
}

// items_in is how many items a list in brackets has: `a int, f fn (b int, c int)` has two. The
// last one is left out if it may be nothing (`rest ...int`).
fn items_in(list string) int {
	toks := lexer.tokens(list).filter(it.kind != .space)
	mut n, mut depth := 0, 0
	for k, t in toks {
		if depth == 0 && t.text == '.' && toks[k..].len > 3 && toks[k + 1].text == '.'
			&& toks[k + 2].text == '.' {
			return n
		}
		if t.kind == .punct && t.text in ['(', '[', '{'] {
			depth++
		} else if t.kind == .punct && t.text in [')', ']', '}'] {
			depth--
		} else if t.text == ',' && depth == 0 && k + 1 < toks.len {
			n++
		}
	}
	return if toks.len == 0 { 0 } else { n + 1 }
}
