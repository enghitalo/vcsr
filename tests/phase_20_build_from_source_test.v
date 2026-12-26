// Phase 20 — `vcsr build` from components (component/entry.v, toolchain/, bundle/).
//
// An app is a folder: src/ has its components and other V, and that is enough. What `vcsr
// build` finds out by itself comes first: the component that the page starts with, the V that
// puts it there, what the page calls. Then what it compiles, for those who have a wasi-sdk
// (the tests that need it say so and stop). What it writes is in phases 08 and 09.
//
//   v -enable-globals test tests/phase_20_build_from_source_test.v
module main

import os
import vcsr.bundle { Bundle }
import vcsr.component { Component }
import vcsr.toolchain

// what a test writes goes in a folder of its own, under one that goes away in the end
const apps = os.join_path(os.temp_dir(), 'vcsr_phase_20_${os.getpid()}')

fn testsuite_end() {
	os.rmdir_all(apps) or {}
}

// app writes the files of an app and returns its folder.
fn app(name string, files map[string]string) string {
	dir := os.join_path(apps, name)
	for file, text in files {
		put(dir, file, text)
	}
	return dir
}

fn put(dir string, file string, text string) {
	path := os.join_path(dir, file)
	os.mkdir_all(os.dir(path)) or { panic(err) }
	os.write_file(path, text) or { panic(err) }
}

// component_v is the V of a component with these fields.
fn component_v(name string, fields string) string {
	return 'module main\n\nimport vcsr\n\n@[vcsr.Component]\nstruct ${name} {\n${fields}\n}\n'
}

const hello = {
	'src/hello.v':    component_v('Hello', '\tname string = "you"')
	'src/hello.html': '<p>hello {{ name }}</p>'
}

fn parts(dir string) []Component {
	return toolchain.generate(os.join_path(dir, 'src')) or { panic(err) }
}

// what an error says, or '' if there is none

fn root_error(comps []Component, name string) string {
	component.root(comps, name) or { return err.msg() }
	return ''
}

fn entry_error(c Component) string {
	c.entry(false) or { return err.msg() }
	return ''
}

fn start_error(src string, comps []Component, name string) string {
	toolchain.entry(src, comps, name) or { return err.msg() }
	return ''
}

fn generate_error(src string) string {
	toolchain.generate(src) or { return err.msg() }
	return ''
}

fn build_error(dir string) string {
	bundle.build(dir) or { return err.msg() }
	return ''
}

// --- the component that the page starts with ---------------------------------

// pair writes the components One and Two, and App if it is among those with a template.
fn pair(name string, uses map[string]string) []Component {
	mut files := map[string]string{}
	for c in ['One', 'Two', 'App'] {
		if c == 'App' && 'App' !in uses {
			continue
		}
		file := 'src/${c.to_lower()}'
		files['${file}.v'] = component_v(c, '\topen vcsr.Prop[bool]')
		files['${file}.html'] = '<div>${uses[c]}</div>'
	}
	return parts(app(name, files))
}

fn test_a_page_starts_with_the_component_that_no_other_uses() {
	comps := pair('root-one', {
		'Two': '<One />'
	})
	assert component.root(comps, '')!.name == 'Two'
	assert component.root(comps, 'One')!.name == 'One'
	assert component.root(comps[..1], '')!.name == 'One'
}

fn test_one_that_holds_itself_is_not_used_by_another() {
	comps := pair('root-self', {
		'Two': '<One /><Two @if="open" />'
	})
	assert component.root(comps, '')!.name == 'Two'
}

fn test_of_several_that_no_other_uses_it_is_app() {
	assert component.root(pair('root-app', {
		'App': ''
	}), '')!.name == 'App'
	assert root_error(pair('root-none', {}), '').starts_with('which component does the page start with? Here no other uses One, Two. Call it App, or name it in app.json: ')
}

fn test_there_is_none_to_start_with_when_each_is_used() {
	comps := pair('root-ring', {
		'One': '<Two @if="open" />'
		'Two': '<One @if="open" />'
	})
	assert root_error(comps, '').contains('Here each one is used by another.')
	assert component.root(comps, 'Two')!.name == 'Two'
	assert root_error(comps, 'Three') == 'there is no component Three, but One, Two'
}

// --- the V that puts it there ------------------------------------------------

fn test_the_entry_exports_a_boot_that_mounts_the_component() {
	comps := parts(app('entry', hello))
	entry := comps[0].entry(false)!
	assert entry.filename == 'entry.gen_d_wasm_browser.v'
	assert entry.source.contains("module main

import vcsr.runtime

fn main() {}

@[export: 'boot']
fn vcsr_boot() {
	mut root := &Hello{}
	runtime.mount_view(root.view(), '#app')
}
")
	assert !comps[0].entry(true)!.source.contains('fn main')
}

fn test_a_component_that_needs_something_cannot_start_the_page() {
	needs := parts(app('entry-needs', {
		'src/hello.v':    component_v('Hello', '\tname string @[required]\n\tage int\n\tcity string @[required]')
		'src/hello.html': '<p>{{ name }}</p>'
	}))
	assert entry_error(needs[0]) == 'the page starts with Hello, and nothing gives it `name`, `city`'
	other := parts(app('entry-module', {
		'src/hello.v':    component_v('Hello', '').replace('module main', 'module pages')
		'src/hello.html': '<p></p>'
	}))
	assert entry_error(other[0]) == 'Hello is in `module pages`, and a page starts with a component of `module main`'
}

fn test_what_a_file_exports_and_whether_it_has_the_main() {
	code := 'module main
// @[export: \'no\'] and fn main() here are a comment
/* @[export: \'nor\'] */
const text = \'@[export: "nope"] fn main() {}\'
#define SAYS fn main() { it\'s C }

@[export: \'boot\'; inline]
fn a() {}

@[inline]
@[if debug ?; export: "dbg"]
fn b() {}

@[markdown: \'x\'] @[export: \'c\']
fn c() {}
'
	assert component.exports(code) == ['boot', 'dbg', 'c']
	assert component.exports("fn f() { x := ['export'] }") == []
	assert !component.has_main(code)
	assert component.has_main(code + 'fn main() {}')
	assert component.has_main('module main\nfn main () {\n}')
	assert !component.has_main('fn (a App) main() {}\nfn main_loop() {}')
}

// --- the files that vcsr writes in src/ ---------------------------------------

fn test_the_v_of_a_component_that_is_gone_goes_too() {
	dir := app('generate', hello)
	put(dir, 'src/bye.v', component_v('Bye', ''))
	put(dir, 'src/bye.html', '<p>bye</p>')
	put(dir, 'src/theirs.gen.v', '// GENERATED by another tool\n// (what is GENERATED by vcsr says so in its first line)\nmodule main\n')
	put(dir, 'src/notes.html', '<p>a page with no V is no component</p>')
	src := os.join_path(dir, 'src')
	parts(dir)
	assert os.exists('${src}/hello.gen.v') && os.exists('${src}/bye.gen.v')
	os.rm('${src}/bye.html')!
	os.rm('${src}/bye.v')!
	assert parts(dir).map(it.name) == ['Hello']
	assert os.exists('${src}/hello.gen.v') && !os.exists('${src}/bye.gen.v')
	assert os.exists('${src}/theirs.gen.v')
	// what did not change is not written again
	os.utime('${src}/hello.gen.v', 1000, 1000)!
	parts(dir)
	assert os.file_last_mod_unix('${src}/hello.gen.v') == 1000
	assert generate_error(dir) == 'there are no components in ${dir}: a component is a name.v and a name.html'
	put(dir, 'src/hello.html', '<p><Hello /></p>')
	assert generate_error(src).contains('<Hello> holds <Hello>, and so on without end')
}

fn test_an_app_that_exports_a_boot_starts_the_page_itself() {
	dir := app('own-boot', hello)
	src := os.join_path(dir, 'src')
	file := os.join_path(src, component.entry_file)
	comps := parts(dir)
	assert toolchain.entry(src, comps, '')! == 'Hello'
	assert os.read_file(file)!.contains('fn main() {}')
	// files that are not compiled for the browser say nothing about it
	put(src, 'a_test.v', "@[export: 'boot']\nfn x() {}\nfn main() {}")
	put(src, 'b_notd_wasm_browser.v', "@[export: 'boot']\nfn x() {}\nfn main() {}")
	put(src, 'c_d_other.v', "@[export: 'boot']\nfn x() {}\nfn main() {}")
	put(src, 'c.js.v', "@[export: 'boot']\nfn x() {}\nfn main() {}")
	assert toolchain.entry(src, comps, '')! == 'Hello'
	assert os.read_file(file)!.contains('fn main() {}')
	// what did not change is not written again
	os.utime(file, 1000, 1000)!
	toolchain.entry(src, comps, '')!
	assert os.file_last_mod_unix(file) == 1000
	// the program has a main: then the entry leaves it out
	put(src, 'd_d_wasm_browser.c.v', 'module main\nfn main() {}')
	assert toolchain.entry(src, comps, '')! == 'Hello'
	assert !os.read_file(file)!.contains('fn main() {}')
	// and a boot: then there is no entry
	put(src, 'e_notd_other.v', "module main\n@[export: 'boot']\nfn start() {}")
	assert toolchain.entry(src, comps, '')! == ''
	assert !os.exists(file)
	assert start_error(src, comps, 'Nope') == ''
	os.rm('${src}/e_notd_other.v')!
	assert start_error(src, comps, 'Nope') == '${src}: there is no component Nope, but Hello'
}

// --- what is compiled ----------------------------------------------------------

fn test_what_is_not_an_app_says_where_one_is() {
	dir := app('nothing', hello)
	assert build_error('${dir}/src') == '${dir}/src is where the components are: build the folder of the app, the one around it'
	assert build_error(apps) == 'there is nothing to build in ${apps}: components go in ${apps}/src, a name.v and a name.html each'
	put(dir, 'app.json', '{"routes": [{"path": "/", "component": "Hello"}, {"path": "/about", "component": "About"}]}')
	assert build_error(dir) == '${dir}/src: the route /about shows About, and there is no component with that name'
	put(dir, 'app.json', '{"routes": [{"path": "/", "component": "Other"}]}')
	assert build_error(dir) == '${dir}/src: there is no component Other, but Hello'
	put(dir, 'app.json', '{')
	assert build_error(dir).starts_with('${dir}/app.json: ')
}

// can_compile reports whether there is a wasi-sdk, and says so if there is none.
fn can_compile(what string) bool {
	toolchain.wasi_sdk() or {
		eprintln('${what}: skipped, ${err.msg()}')
		return false
	}
	return true
}

fn holds(b Bundle, text string) bool {
	return b.text(b.find('core.*.wasm') or { panic(err) }) or { panic(err) }.contains(text)
}

fn test_a_folder_of_components_is_all_it_takes() {
	if !can_compile(@FN) {
		return
	}
	dir := app('whole', hello)
	put(dir, 'src/store/store.v', "module store\n\n@[export: 'refresh']\npub fn refresh() {\n\tprintln('again')\n}\n")
	put(dir, 'src/more.v', "module main\n\nimport store\n\n@[export: 'more']\nfn more() {\n\tstore.refresh()\n}\n\nfn never_called() {\n\tprintln('nobody asks for this')\n}\n")
	put(dir, 'src/native_notd_wasm_browser.v', "module main\n\n@[export: 'native']\nfn native() {}\n")
	// V finds the module vcsr with the one that builds, not where the user has his modules
	modules := os.getenv('VMODULES')
	os.setenv('VMODULES', dir, true)
	quick := bundle.build(dir)!
	os.setenv('VMODULES', modules, true)
	assert quick.root == 'Hello' && quick.warnings.len == 0
	assert quick.names().len == 4 // core, app.js, the page and the manifest
	core := quick.find('core.*.wasm')!
	assert holds(quick, 'Hello__view')
	// a release is smaller, has no names of functions, and comes compressed
	small := bundle.build(dir, release: true)!
	assert !holds(small, 'Hello__view')
	name := small.find('core.*.wasm')!
	assert small.bytes(name)!.len < quick.bytes(core)!.len
	assert small.bytes(name)!.len < 51_000 // with -O2 it is 53 KB, and 49 KB with -Oz
	assert small.bytes(name + '.gz')!.len < small.bytes(name)!.len
	assert !os.exists('${dir}/dist/${core}')
	// the page can call what the app exports, and what nothing uses is not there
	for called in ['_vinit', 'boot', 'refresh', 'more', 'memory', '__indirect_function_table'] {
		assert holds(small, [u8(called.len)].bytestr() + called), called
	}
	assert holds(small, 'again') && !holds(small, 'nobody asks for this')
	// nothing is left of the work
	assert !os.exists(os.join_path(os.temp_dir(), 'vcsr_${os.getpid()}'))
}

fn test_two_builds_at_the_same_time() {
	if !can_compile(@FN) {
		return
	}
	one := app('one-of-two', hello)
	two := app('two-of-two', hello)
	child := os.fork()
	bundle.build(if child == 0 { two } else { one })!
	if child == 0 {
		exit(0)
	}
	os.wait()
	assert os.exists('${one}/dist/index.html') && os.exists('${two}/dist/index.html')
}

fn test_the_pages_of_an_app_are_all_in_its_one_module() {
	if !can_compile(@FN) {
		return
	}
	dir := app('pages', hello)
	put(dir, 'src/bye.v', component_v('Bye', ''))
	put(dir, 'src/bye.html', '<p>bye</p>')
	put(dir, 'app.json', '{"routes": [{"path": "/", "component": "Hello"}, {"path": "/bye", "component": "Bye"}]}')
	b := bundle.build(dir)!
	assert b.root == 'Routes' && b.names().len == 4
	assert holds(b, 'Hello__view') && holds(b, 'Bye__view')
}

fn test_what_is_missing_when_there_is_no_wasi_sdk() {
	dir := app('no-sdk', hello)
	sdk := os.getenv_opt('WASI_SDK')
	os.setenv('WASI_SDK', dir, true)
	err := build_error(dir)
	put(dir, 'bin/clang', 'a clang alone, with no C library for wasm')
	half := build_error(dir)
	if path := sdk {
		os.setenv('WASI_SDK', path, true)
	} else {
		os.unsetenv('WASI_SDK')
	}
	assert err.starts_with('there is no wasi-sdk at ${dir}: get one from https://') && half == err
}

// V 0.5.3 has no closures that capture in the browser, and a newer V has
fn test_a_closure_works_or_is_an_error_of_the_build() {
	if !can_compile(@FN) {
		return
	}
	dir := app('closure', hello)
	put(dir, 'src/more.v', "module main\n\nstruct Sum {\nmut:\n\tn int\n}\n\nfn (mut s Sum) change(f fn (n int) int) {\n\ts.n = f(s.n)\n}\n\nfn (mut s Sum) add(x int) {\n\ts.change(fn [x] (n int) int {\n\t\treturn n + x\n\t})\n}\n\n@[export: 'more']\nfn more() int {\n\tmut s := Sum{}\n\ts.add(2)\n\treturn s.n\n}\n")
	err := build_error(dir)
	if os.exists(os.join_path(@VEXEROOT, 'vlib', 'builtin', 'closure', 'closure_wasm32.c.v')) {
		assert err == ''
	} else {
		assert err.starts_with('Sum.add makes a closure that captures (`fn [x] () { … }`')
	}
	// one that captures nothing is a plain function
	put(dir, 'src/more.v', os.read_file('${dir}/src/more.v')!.replace('fn [x]', 'fn').replace('n + x', 'n + 1'))
	assert build_error(dir) == ''
}

fn test_an_error_leaves_the_page_that_was_there() {
	if !can_compile(@FN) {
		return
	}
	dir := app('broken', hello)
	bundle.build(dir)!
	before := os.ls('${dir}/dist')!.sorted()
	put(dir, 'src/more.v', 'module main\n\nfn more() int {\n\treturn missing\n}\n')
	err := build_error(dir)
	assert err.starts_with('V failed:\n') && err.contains('more.v:4') && err.contains('missing')
	assert os.ls('${dir}/dist')!.sorted() == before
}
