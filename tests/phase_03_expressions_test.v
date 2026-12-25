// Phase 03 — The V in a template: what is a name in an expression, and which names of the
// component it reads (lexer/). Codegen writes them in full (`p.count.get()`), and a name that
// the component does not have is an error (phase 04).
module main

import vcsr.lexer

fn test_lexer_is_lossless() {
	for e in ['a + b', "'it\\'s \${x}' + y", 'int(n) < 1e5 && m.len > 0x_ff', '`c` == r', '0..n'] {
		assert lexer.tokens(e).map(it.text).join('') == e
	}
}

fn test_comments_are_space() {
	for e in ['n /* ( */ + m', "/* it's */ n + m // the end (", 'n // so many :)\n + m',
		'n /* a /* b */ c */ + m', 'n /* /*/ + m', 'n /*/ x */ + m'] {
		toks := lexer.tokens(e)
		assert toks.map(it.text).join('') == e
		assert toks.filter(it.kind != .space).map(it.text) == ['n', '+', 'm'], e
	}
	assert lexer.free_idents("'http://x' + n / m") == ['n', 'm']
	assert lexer.free_idents('n /* m') == ['n', 'm'] // it never ends: V says so
	assert lexer.free_idents('n /') == ['n']
}

fn test_free_idents_skips_literals_keywords_and_members() {
	assert lexer.free_idents('count < 10') == ['count']
	assert lexer.free_idents('1e5 + 0xff + 1_000 + 3.14 + 2e-3') == []
	assert lexer.free_idents('int(x) + i64(y)') == ['x', 'y']
	assert lexer.free_idents('if on { a } else { b }') == ['on', 'a', 'b']
	assert lexer.free_idents('item.name in names') == ['item', 'names']
	assert lexer.free_idents('items.filter(it.done).len') == ['items']
	assert lexer.free_idents('items.sorted(a.n < b.n)') == ['items'] // V's names for the elements
	assert lexer.free_idents('a.sorted(b > a).len + b') == ['a', 'b']
	assert lexer.free_idents('0..n') == ['n']
	assert lexer.free_idents('`c` == r') == ['r']
}

// `$event` is an identifier; any other `$name` is V's, and stays apart
fn test_the_event_is_an_identifier() {
	assert lexer.free_idents('name.set($event.value)') == ['name', '$event']
	assert lexer.free_idents("say('\${$event.key}!')") == ['say', '$event']
	assert lexer.free_idents("say('$event')") == ['say']
	assert '$event' !in lexer.free_idents('go($events, $env("X"))')
	assert lexer.tokens('go($event)').map(it.text) == ['go', '(', '$event', ')']
}

fn test_free_idents_sees_inside_string_interpolation_and_past_escapes() {
	assert lexer.free_idents("'it\\'s' + w") == ['w']
	assert lexer.free_idents("'Hi \${name}, you have \${count + 1}' + tail") == ['name', 'count',
		'tail']
	assert lexer.free_idents("'\${user.name}'") == ['user']
	// a raw string has no escapes and no interpolations
	assert lexer.free_idents("path.replace(r'\\', sep)") == ['path', 'sep']
	assert lexer.free_idents('r\'\${a}\' + r + \'r\' + r"\\"') == ['r']
	assert lexer.free_idents("'\${path.replace(r'\\', sep)}' + b") == ['path', 'sep', 'b']
}

fn test_format_specifiers_in_interpolations_are_not_identifiers() {
	// #23: in `${price:.2f}` everything after the first top-level `:` is V's
	// format spec, not code
	assert lexer.free_idents("'\${price:.2f}'") == ['price']
	assert lexer.free_idents("'\${n:05d}|\${n:x}|\${label:-5s}|\${n:8}'") == ['n', 'label']
	assert lexer.free_idents("'\${m['a:b']:5} \${f(v):x}'") == ['m', 'f', 'v']
	spec := lexer.tokens("'\${n:x}'").filter(it.kind == .str).map(it.text)
	assert spec == ["'", ':x', "'"]
	for e in ["'\${price:.2f}'", "'\${m['a:b']:5}'"] {
		assert lexer.tokens(e).map(it.text).join('') == e // still lossless
	}
}

fn test_rune_literals_inside_interpolations_do_not_unbalance_braces() {
	// #29: a `{` or quote rune inside `${}` must not move the closing `}`
	assert lexer.free_idents("'\${`{`} name: \${name}'") == ['name']
	assert lexer.free_idents("'\${`'`} and \${b}'") == ['b']
	assert lexer.free_idents("'\${`\\``} or \${c}'") == ['c']
}
