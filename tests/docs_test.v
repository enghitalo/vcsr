// The documents: each link leads somewhere, and the components that they show can be built.
module main

import os
import vcsr.toolchain

const repo = os.dir(os.dir(@FILE))

fn documents() []string {
	mut found := []string{}
	for path in os.walk_ext(repo, '.md') {
		if !path.contains('/node_modules/') && !path.contains('/.git/') {
			found << path
		}
	}
	return found
}

// lines_of has the lines of a document that are not in a block of code.
fn lines_of(text string) []string {
	mut lines := []string{}
	mut in_code := false
	for line in text.split_into_lines() {
		if line.trim_left('> ').starts_with('```') {
			in_code = !in_code
		} else if !in_code {
			lines << line
		}
	}
	return lines
}

fn without_code(line string) string {
	mut out := ''
	for i, part in line.split('`') {
		if i % 2 == 0 {
			out += part
		}
	}
	return out
}

// anchor is the id that GitHub gives a heading.
fn anchor(heading string) string {
	mut id := ''
	for c in heading.trim_left('#').trim_space().to_lower().runes() {
		if c == ` ` {
			id += '-'
		} else if c in [`-`, `_`] || (c >= `a` && c <= `z`) || (c >= `0` && c <= `9`) || c > 127 {
			if c !in [`—`, `→`, `’`] {
				id += c.str()
			}
		}
	}
	return id
}

fn anchors(path string) []string {
	return lines_of(os.read_file(path) or { panic(err) }).filter(it.starts_with('#')).map(anchor(it))
}

// links has where the links of a document lead: `[text](here)`.
fn links(path string) []string {
	mut found := []string{}
	// a link may have a line break in its text
	text := lines_of(os.read_file(path) or { panic(err) }).map(without_code(it)).join(' ')
	for part in text.split('](')[1..] {
		found << part.all_before(')')
	}
	return found
}

fn test_every_link_leads_somewhere() {
	docs := documents()
	assert docs.len > 20
	mut seen := 0
	mut broken := []string{}
	for path in docs {
		for link in links(path) {
			if link.contains('://') {
				continue
			}
			seen++
			file := link.all_before('#')
			to := if file == '' { path } else { os.join_path(os.dir(path), file) }
			name := path.all_after(repo + '/')
			if !os.exists(to) {
				broken << '${name}: ${link}'
			} else if link.contains('#') && link.all_after('#') !in anchors(to) {
				broken << '${name}: ${link} (no such heading)'
			}
		}
	}
	assert broken == []
	assert seen > 150
}

struct Block {
	lang string
	text string
}

// blocks has the blocks of code of a document.
fn blocks(path string) []Block {
	mut found := []Block{}
	for i, part in (os.read_file(path) or { panic(err) }).split('\n```') {
		if i % 2 == 1 {
			found << Block{part.all_before('\n'), part.all_after_first('\n') + '\n'}
		}
	}
	return found
}

// A V file with a component and the template after it are an app.
fn check_first_app(document string) ! {
	all := blocks(os.join_path(repo, document))
	for i, b in all {
		if b.lang != 'v' || !b.text.starts_with('module main') || i + 1 >= all.len {
			continue
		}
		assert all[i + 1].lang == 'html', document
		dir := os.join_path(os.vtmp_dir(), 'vcsr_docs_${os.getpid()}')
		src := os.join_path(dir, 'src')
		os.mkdir_all(src)!
		defer {
			os.rmdir_all(dir) or {}
		}
		os.write_file(os.join_path(src, 'app.v'), b.text)!
		os.write_file(os.join_path(src, 'app.html'), all[i + 1].text)!
		if _ := toolchain.wasi_sdk() {
			assert toolchain.compile_wasm(src)!.wasm.len > 0
		} else {
			eprintln('${document}: ${err.msg()}. Only the V of its app is checked')
			assert toolchain.generate(src)!.len == 1
		}
		return
	}
	return error('${document} has no app')
}

fn test_the_app_of_the_readme() {
	check_first_app('README.md')!
}

fn test_the_app_of_the_guide() {
	check_first_app('docs/COMPONENTS.md')!
}
