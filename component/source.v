module component

import vcsr.lexer

// How vcsr reads a logic file: only its code, never what a comment or a string
// of it says, and only the struct that the file marks as the component.

// code_only is a V source with its comments, its C directives (`#flag`) and what is in its
// strings blanked out, byte for byte: what is found in it is code, and is at the same place
// in the source. If a string or a comment never ends, there is no telling which is which,
// and the source comes back as it is: V says where the quote is missing.
fn code_only(src string) string {
	mut code := src.bytes()
	mut i := 0
	for i < src.len {
		start := i
		next := if i + 1 < src.len { src[i + 1] } else { u8(0) }
		if src[i] in [`'`, `"`, `\``] {
			i = literal_end(src, i) or { return src }
			blank(mut code, start + 1, i - 1) // the quotes stay: there is a value
			continue
		}
		if src[i] == `/` && next in [`/`, `*`] {
			i = lexer.comment_end(src, i, src.len) or { return src }
		} else if src[i] == `#` && next != `[` {
			i = src.index_after_('\n', i)
			if i < 0 {
				i = src.len
			}
		} else {
			i++
			continue
		}
		blank(mut code, start, i)
	}
	return code.bytestr()
}

fn blank(mut code []u8, from int, to int) {
	for k in from .. to {
		if code[k] != `\n` {
			code[k] = ` `
		}
	}
}

// literal_end is the index just past the string or rune whose quote is at `i`, or none if a
// quote is missing. The word that touches a string can be its prefix or a keyword of V's
// (`return'x'`, `'x'in list`). With any other, this is the wrong quote, or an apostrophe in a
// comment.
fn literal_end(src string, i int) ?int {
	mut from := i
	for from > 0 && lexer.is_ident_part(src[from - 1]) {
		from--
	}
	before := src[from..i]
	end := if before in ['r', 'c'] {
		lexer.quoted_end(src, i)
	} else if before in ['', 'js'] || lexer.is_keyword(before) {
		lexer.string_end(src, i)
	} else {
		return none
	}
	if end < i + 2 || src[end - 1] != src[i] {
		return none
	}
	mut to := end
	for to < src.len && lexer.is_ident_part(src[to]) {
		to++
	}
	return if to == end || lexer.is_keyword(src[end..to]) { end } else { none }
}

// Import is an `import` of a logic file.
struct Import {
	path  string   // the module: `app.store` (vcsr is `vcsr` wherever it is installed)
	alias string   // what the file calls it: `store`, or the name after `as`
	names []string // what it takes out of it by name: `import app.store { Post }`
}

fn parse_imports(code string) []Import {
	mut out := []Import{}
	toks := lexer.tokens(code).filter(it.kind != .space).map(it.text)
	for i := 0; i + 1 < toks.len; i++ {
		if toks[i] != 'import' {
			continue
		}
		i++
		mut path := toks[i]
		for i + 2 < toks.len && toks[i + 1] == '.' {
			path += '.' + toks[i + 2]
			i += 2
		}
		mut alias := path.all_after_last('.')
		if i + 2 < toks.len && toks[i + 1] == 'as' {
			alias = toks[i + 2]
			i += 2
		}
		mut names := []string{}
		if i + 1 < toks.len && toks[i + 1] == '{' {
			for i + 1 < toks.len && toks[i] != '}' {
				i++
				names << toks[i]
			}
		}
		out << Import{
			path:  if path.ends_with('.vcsr') { 'vcsr' } else { path }
			alias: alias
			names: names
		}
	}
	return out
}

// module_of is the module the file is in, which only attributes may go before.
fn module_of(code string) string {
	mut rest := code.trim_space()
	for rest.starts_with('@[') {
		rest = rest.all_after_first(']').trim_space()
	}
	words := rest.all_before('\n').fields()
	return if words.len > 1 && words[0] == 'module' { words[1] } else { 'main' }
}

// type_parts is a type cut into its names, each with its module (`app.store.Post`), and
// what is around them.
fn type_parts(typ string) []string {
	mut out := []string{}
	mut room := false // before this token. V takes `& vcsr . Signal [int]` too
	for t in lexer.tokens(typ) {
		if t.kind == .space {
			room = out.len > 0
			continue
		}
		last := if out.len > 0 { out.last() } else { '' }
		if last != '' && (t.text == '.' || last.ends_with('.')) {
			out[out.len - 1] += t.text
		} else {
			if room && last != '&' && !(t.text == '[' && last.contains('.')) {
				out << ' '
			}
			out << t.text
		}
		room = false
	}
	return out
}

// in_full is a type of the file with the names of other modules written in full:
// `st.Post`, or a `Post` that it imports by name, is `app.store.Post`.
fn in_full(typ string, imports []Import) string {
	mut out := ''
	for part in type_parts(typ) {
		mut name := part
		for i in imports {
			if part.all_before('.') == i.alias && part.contains('.') {
				name = '${i.path}.${part.all_after('.')}'
			} else if part in i.names && part.is_identifier() {
				name = '${i.path}.${part}'
			}
		}
		out += name
	}
	return out
}

// component_mark is where the attribute that marks the component's struct starts
// in the code (0 if there is none): `@[vcsr.Component]`, alone or beside others
// (`@[vcsr.Component; heap]`). Another library may have a `Component` attribute too, so
// it takes the whole name. `component` is how the mark was written before V refused
// attributes that nothing declares.
fn component_mark(code string, imports []Import) int {
	mut at := code.index_after_('@[', 0)
	for at >= 0 {
		end := closing(code, at + 1)
		if attributes(code[at + 2..end]).any(in_full(it, imports) in ['component', 'vcsr.Component']) {
			return at
		}
		at = code.index_after_('@[', end)
	}
	return 0
}

// closing is where the bracket at `open` is closed, or the end of `code` if it is not.
fn closing(code string, open int) int {
	mut depth := 0
	for k in open .. code.len {
		if code[k] in [`(`, `[`, `{`] {
			depth++
		} else if code[k] in [`)`, `]`, `}`] {
			depth--
			if depth == 0 {
				return k
			}
		}
	}
	return code.len
}

// attributes are those of a `@[…]` that are just a name, as the mark is. Others have a value
// (`table: 'todos'`) or arguments (`Route(path: '/')`), and the names in a condition
// (`if debug && linux`) are none. V takes two with no more than a space between them.
fn attributes(group string) []string {
	toks := lexer.tokens(group).filter(it.kind != .space)
	mut names := []string{}
	mut i := 0
	for i < toks.len {
		if toks[i].kind !in [.ident, .keyword] {
			i++
			continue
		}
		before := if i > 0 { toks[i - 1].text } else { '' }
		mut name := toks[i].text
		i++
		for i + 1 < toks.len && toks[i + 1].kind == .member {
			name += '.' + toks[i + 1].text
			i += 2
		}
		after := if i < toks.len { toks[i].text } else { '' }
		if after == ':' {
			i += 2
		} else if after == '(' {
			end := token_at(toks, ')', i)
			if end == i + 1 { // `vcsr.Component()`
				names << name
			}
			i = end
		} else if before !in ['if', '&', '|', '!', '('] {
			names << name
		}
	}
	return names
}

// token_at is where the next `text` is in `toks`, from `i` on, or the end of them.
fn token_at(toks []lexer.Token, text string, i int) int {
	for k in i .. toks.len {
		if toks[k].text == text {
			return k
		}
	}
	return toks.len
}
