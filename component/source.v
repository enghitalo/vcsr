module component

import vcsr.bind

// How vcsr reads a logic file: only its code, never what a comment or a string
// of it says, and only the struct that the file marks as the component.

// code_only is a V source with its comments, its strings and its C directives (`#flag`)
// blanked out, byte for byte: what is found in it is code, and is at the same place in the
// source. If a string or a comment never ends, there is no telling which is which, and the
// source comes back as it is: V says where the quote is missing.
fn code_only(src string) string {
	mut code := src.bytes()
	mut i := 0
	for i < src.len {
		mut start := i
		next := if i + 1 < src.len { src[i + 1] } else { u8(0) }
		if src[i] in [`'`, `"`, `\``] {
			prefix := if i > 0 { src[i - 1] } else { u8(0) }
			end := if prefix == `r` { // r'c:\' has no escapes
				index_of(src, src[i..i + 1], i + 1) + 1
			} else {
				bind.string_end(src, i)
			}
			if end < i + 2 || src[end - 1] != src[i] {
				return src
			}
			if prefix in [`r`, `c`] {
				start--
			}
			i = end
		} else if src[i] == `/` && next == `*` {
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
		for k in start .. i {
			if code[k] != `\n` {
				code[k] = ` `
			}
		}
	}
	return code.bytestr()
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
	mut at := index_of(code, '@[', 0)
	for at >= 0 {
		end := index_of(code, ']', at)
		if end < 0 {
			break
		}
		if attributes(code[at + 2..end]).any(it in names) {
			return at
		}
		at = index_of(code, '@[', end)
	}
	return 0
}

// attributes are the names in a `@[…]`. V takes them with a `;` or a `,` between them, or
// just a space or a new line; what goes after a colon is a value.
fn attributes(group string) []string {
	mut names := []string{}
	mut last := ''
	for t in bind.tokens(group) {
		if t.kind == .space {
			continue
		}
		if t.kind == .member && names.len > 0 {
			names[names.len - 1] += '.' + t.text
		} else if t.kind == .ident && last != ':' {
			names << t.text
		}
		last = t.text
	}
	return names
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
