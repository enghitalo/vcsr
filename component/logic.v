// Reading a component's logic file, `name.v`: the component's struct (name, fields,
// methods), and what the file declares about its types, which codegen uses to name
// the type of a list's items (see types.v). It is a focused scan, not a V parser:
// enough to resolve template references and write receivers.
module component

import vcsr.bind

// Logic is what vcsr reads from `name.v`.
struct Logic {
	name    string
	fields  []Field
	methods []string
	types   Types
}

// Types is what the logic file says about types: that of each field and what each
// method returns, by `Struct.member`.
struct Types {
mut:
	fields   map[string]string
	returns  map[string]string
	aliases  map[string]string // `type Names = []string`
	imported []string          // the names it imports by themselves: `import store { Post }`
}

// real is what `typ` stands for, if it is another name of a type.
fn (t Types) real(typ string) string {
	mut out := typ
	for _ in 0 .. t.aliases.len {
		out = t.aliases[out] or { return out }
	}
	return out
}

fn parse_logic(source string) !Logic {
	text := code_only(source)
	at := find_word_from(text, 'struct', component_mark(text))
	if at < 0 {
		return error('no @[vcsr.Component] struct found in logic file')
	}
	name, body := struct_at(text, at)!
	mut types := Types{
		imported: parse_imports(text)
	}
	for i := find_word_from(text, 'struct', 0); i >= 0; i = find_word_from(text, 'struct', i + 1) {
		owner, members := struct_at(text, i) or { continue }
		for f in parse_fields(members) {
			types.fields['${owner}.${f.name}'] = f.decl
		}
	}
	for line in text.split('\n') {
		words := line.trim_space().trim_string_left('pub ').fields()
		if words.len > 3 && words[0] == 'type' && words[2] == '=' {
			types.aliases[words[1]] = words[3..].join(' ')
		}
	}
	mut methods := []string{}
	for m in parse_methods(text) {
		types.returns['${m.owner}.${m.name}'] = m.returns
		if m.owner == name {
			methods << m.name
		}
	}
	return Logic{
		name:    name
		fields:  parse_fields(body)
		methods: methods
		types:   types
	}
}

// struct_at reads the name and the body of the struct whose `struct` is at `at`.
fn struct_at(src string, at int) !(string, string) {
	mut j := at + 'struct'.len
	for j < src.len && is_space(src[j]) {
		j++
	}
	start := j
	for j < src.len && bind.is_ident_part(src[j]) {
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

fn parse_fields(body string) []Field {
	mut out := []Field{}
	mut depth := 0 // brackets open at the start of a line: it goes on with a default value
	for raw in body.split('\n') {
		top := depth == 0
		for c in raw {
			if c in [`(`, `[`, `{`] {
				depth++
			} else if c in [`)`, `]`, `}`] {
				depth--
			}
		}
		line := raw.trim_space()
		// an access modifier (`mut:`, `pub mut:`, …) and an embedded struct (`Base`)
		// are one word, or end with a colon
		if !top || line.ends_with(':') || line.fields().len < 2 {
			continue
		}
		// `name type [= default] [@[attribute]]`
		name := line.fields()[0]
		if !name.is_identifier() {
			continue
		}
		decl := line[name.len..].all_before('=').all_before('@[').trim_space()
		inner := signal_value(decl)
		out << Field{
			name:      name
			typ:       if inner != '' { inner } else { decl }
			decl:      decl
			is_signal: inner != ''
		}
	}
	return out
}

// Method is a method the logic file defines.
struct Method {
	owner   string // the type of its receiver
	name    string
	returns string // the type it returns, or ''
}

fn parse_methods(src string) []Method {
	mut out := []Method{}
	for i := find_word_from(src, 'fn', 0); i >= 0; i = find_word_from(src, 'fn', i + 1) {
		mut j := i + 'fn'.len
		for j < src.len && is_space(src[j]) {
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
		for j < src.len && is_space(src[j]) {
			j++
		}
		start := j
		for j < src.len && bind.is_ident_part(src[j]) {
			j++
		}
		name := src[start..j]
		if name == '' || receiver.len == 0 {
			continue
		}
		mut returns := ''
		if j < src.len && src[j] == `(` {
			returns = src[closing(src, j)..].all_before('\n').all_before('{').trim_string_left(')').trim_space()
		}
		out << Method{
			owner:   receiver.last().trim_left('&')
			name:    name
			returns: returns
		}
	}
	return out
}

// parse_imports lists the names the file imports by themselves.
fn parse_imports(src string) []string {
	mut out := []string{}
	for i := find_word_from(src, 'import', 0); i >= 0; i = find_word_from(src, 'import', i + 1) {
		line := src[i..].all_before('\n')
		if line.contains('{') {
			open := i + line.index_u8(`{`)
			out << src[open + 1..closing(src, open)].replace(',', ' ').fields()
		}
	}
	return out
}
