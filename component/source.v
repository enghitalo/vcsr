module component

import vcsr.bind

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
		if src[i] == `/` && next == `*` {
			i = comment_end(src, i) or { return src }
		} else if (src[i] == `/` && next == `/`) || (src[i] == `#` && next != `[`) {
			i = index_of(src, '\n', i)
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
// quote is missing. V has no name right before a string but for its prefix, and none right
// after it: there, this is the wrong quote, or an apostrophe in a comment.
fn literal_end(src string, i int) ?int {
	mut from := i
	for from > 0 && bind.is_ident_part(src[from - 1]) {
		from--
	}
	end := match src[from..i] {
		'', 'js' { bind.string_end(src, i) }
		'r' { index_of(src, src[i..i + 1], i + 1) + 1 } // r'c:\' has no escapes
		'c' { bind.quoted_end(src, i) } // c'${' has no interpolation
		else { return none }
	}
	if end < i + 2 || src[end - 1] != src[i] || (end < src.len && bind.is_ident_part(src[end])) {
		return none
	}
	return end
}

// comment_end is the index just past the `/* … */` that starts at `i`, or none if it never
// ends. They nest, but a `/*/` inside one closes it, as in V.
fn comment_end(src string, i int) ?int {
	mut depth := 1
	for k := i + 2; k + 1 < src.len; k++ {
		if src[k] == `*` && src[k + 1] == `/` {
			depth--
			k++
			if depth == 0 {
				return k + 1
			}
		} else if src[k] == `/` && src[k + 1] == `*` && k + 2 < src.len && src[k + 2] != `/` {
			depth++
			k++
		}
	}
	return none
}

// component_mark is where the attribute that marks the component's struct starts
// in the code (0 if there is none): `@[vcsr.Component]`, alone or beside others
// (`@[vcsr.Component; heap]`).
fn component_mark(code string) int {
	names := mark_names(code)
	for at := index_of(code, '@[', 0); at >= 0; at = index_of(code, '@[', at + 2) {
		if attributes(code[at + 2..closing(code, at + 1)]).any(it in names) {
			return at
		}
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
	toks := bind.tokens(group).filter(it.kind != .space)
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
fn token_at(toks []bind.Token, text string, i int) int {
	for k in i .. toks.len {
		if toks[k].text == text {
			return k
		}
	}
	return toks.len
}

// mark_names are the names that the file's imports give the mark. Another
// library may have a `Component` attribute too, so it takes more than the last
// part of the name. `component` is how the mark was written before V refused
// attributes that nothing declares.
fn mark_names(code string) []string {
	mut names := ['component', 'vcsr.Component']
	toks := bind.tokens(code).filter(it.kind != .space).map(it.text)
	for i := 0; i + 1 < toks.len; i++ {
		if toks[i] != 'import' {
			continue
		}
		i++
		for i + 2 < toks.len && toks[i + 1] == '.' {
			i += 2
		}
		if toks[i] != 'vcsr' {
			continue
		}
		if i + 2 < toks.len && toks[i + 1] == 'as' {
			names << toks[i + 2] + '.Component'
			i += 2
		}
		if i + 1 < toks.len && toks[i + 1] == '{' {
			for i + 1 < toks.len && toks[i] != '}' {
				i++
				if toks[i] == 'Component' {
					names << 'Component'
				}
			}
		}
	}
	return names
}
