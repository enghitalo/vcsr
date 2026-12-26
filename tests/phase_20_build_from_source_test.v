// Phase 20 — `vcsr build` from components (component/entry.v, toolchain/, bundle/, serve/).
//
// An app is a folder: src/ has its components and other V, and that is enough. What `vcsr
// build` finds out by itself comes first: the component that the page starts with, the V that
// puts it there, what the page calls. Then what it compiles, for those who have a wasi-sdk
// (the tests that need it say so and stop), and the page and the server around it.
//
//   v -enable-globals test tests/phase_20_build_from_source_test.v
module main

import encoding.binary
import enghitalo.vanilla.socket
import net
import os
import vcsr.bundle { Bundle }
import vcsr.component { Component }
import time
import vcsr.router
import vcsr.serve
import vcsr.toolchain

$if !windows {
	#include <sys/file.h>
	#include <sys/resource.h>
}
$if linux {
	#include <sys/inotify.h>
}

struct C.rlimit {
	rlim_cur u64
	rlim_max u64
}

fn C.flock(fd i32, operation i32) i32
fn C.setrlimit(what i32, limit &C.rlimit) i32
fn C.inotify_init() i32
fn C.inotify_add_watch(fd i32, path &char, what u32) i32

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
	assert entry.compiles_with_stock_v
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

// --- the page, of an app that comes with its module ---------------------------

// comes_with is an app with a module that does nothing, and the files given.
fn comes_with(name string, files map[string]string) string {
	dir := app(name, files)
	put(dir, 'build/core.wasm', '\0asm\x01\0\0\0')
	return dir
}

fn page(dir string) string {
	return bundle.build(dir) or { return err.msg() }.text('index.html') or { err.msg() }
}

fn test_the_default_page_has_the_title_and_the_place_of_the_app() {
	plain := page(comes_with('page-plain', {}))
	assert plain.contains('<title>page-plain</title>') && plain.contains('<div id="app"></div>')
	named := page(comes_with('page-named', {
		'app.json': '{"name": "Salt & <b>Pepper</b>"}'
	}))
	assert named.contains('<title>Salt &amp; &lt;b>Pepper&lt;/b></title>') || named.contains('<title>Salt &amp; &lt;b&gt;Pepper&lt;/b&gt;</title>')
}

fn test_a_page_of_its_own_gets_the_tags_at_the_end_of_its_head() {
	dir := comes_with('page-own', {
		'index.html': '<!doctype html>\n<!-- a --><!-- </head> -->\n<HEAD>\n  <title>mine</title>\n </HEAD>\n<body><b id=app>…</b></body>\n'
	})
	b := bundle.build(dir)!
	core, js := b.find('core.*.wasm')!.name, b.find('app.*.js')!.name
	assert b.text('index.html')! == '<!doctype html>\n<!-- a --><!-- </head> -->\n<HEAD>\n  <title>mine</title>
  <link rel="preload" href="/${core}" as="fetch" type="application/wasm" crossorigin>
  <script type="module" src="/${js}"></script>
 </HEAD>\n<body><b id=app>…</b></body>\n'
	assert b.text(js)!.ends_with("\nboot(new URL('${core}', import.meta.url));\n")
	put(dir, 'index.html', '<head><title>x</title></head><body></body>')
	assert page(dir).contains('<title>x</title>  <link rel="preload"')
	put(dir, 'index.html', '<!-- </head> --><body></body>')
	assert page(dir) == '${dir}/index.html: the tags that load the app go before </head>, and there is none'
	put(dir, 'index.html', '<!-- </head>')
	assert page(dir) == '${dir}/index.html: the tags that load the app go before </head>, and there is none'
	// what a page says is no tag, and a letter can take other bytes as a small one
	put(dir, 'index.html', '<title>İstanbul </head></title><script>say("</head>")</script></head ><p id = "app">')
	assert page(dir).contains('</script>  <link rel="preload"')
	assert page(dir).ends_with('></script>\n</head ><p id = "app">')
}

fn test_an_app_that_comes_with_its_module_can_bring_what_loads_it() {
	b := bundle.build(comes_with('own-loader', {
		'src/loader.js': "load('__CORE_WASM__')"
	}))!
	assert b.text(b.find('app.*.js')!.name)! == "load('/${b.find('core.*.wasm')!.name}')"
}

fn test_an_app_that_comes_with_its_modules_has_one_for_each_lazy_route() {
	dir := comes_with('own-chunks', {
		'app.json': '{"routes": [{"path": "/", "component": "Home"}, {"path": "/a/:id/b", "component": "B", "lazy": true}]}'
	})
	put(dir, 'build/route-a-id-b.wasm', '\0asm\x01\0\0\0')
	b := bundle.build(dir)!
	assert b.has(b.find('route-a-id-b.*.wasm')!.name)
	assert b.meta.prefetch_routes == ['a-id-b'] && b.meta.warnings.len == 0
}

fn test_a_build_removes_what_the_one_before_left_and_nothing_else() {
	dir := comes_with('stale', {
		'src/styles.css': 'p { color: red }'
	})
	first := bundle.build(dir, release: true)!
	mine := ['mine.txt', 'core.js', 'core.facade.jpg', 'app.20241225.pdf', 'app.v1.abcdef.map.txt',
		'route-66.202412.jpg']
	for name in mine {
		put(dir, 'dist/${name}', 'of the user')
	}
	put(dir, 'dist/.part/core.wasm', 'of a build that was stopped')
	put(dir, 'src/styles.css', 'p { color: blue }')
	// what is not in the folder is nothing that a build wrote
	put(dir, 'mine.txt', 'of the user')
	manifest := first.text('manifest.json')!
	put(dir, 'dist/manifest.json', manifest.replace('"entries": [', '"entries": [{"name": "../mine.txt"},'))
	assert os.read_file('${dir}/dist/manifest.json')! != manifest
	second := bundle.build(dir)!
	mut expected := second.names()
	expected << mine
	assert os.ls('${dir}/dist')!.sorted() == expected.sorted()
	assert os.exists('${dir}/mine.txt')
	assert first.has(first.find('app.*.css')!.name + '.br') && !second.has(second.find('app.*.css')!.name + '.br')
}

fn test_a_build_that_does_not_fit_leaves_what_was_there() {
	dir := comes_with('full', {})
	first := bundle.build(dir)!
	app := first.find('app.*.js')!.name
	size := first.bytes(app)!.len
	before := os.ls('${dir}/dist')!.sorted()
	page := os.read_file('${dir}/dist/index.html')!
	put(dir, 'src/styles.css', 'p { color: blue }')
	// a disk that is full in the middle of app.js, and one that has no room for the end of it
	for room, why in {
		4096:     'File too large'
		size - 1: 'the disk took ${size - 1} of its ${size} bytes'
	} {
		if os.fork() == 0 {
			os.signal_ignore(.xfsz)
			C.setrlimit(C.RLIMIT_FSIZE, &C.rlimit{u64(room), u64(room)})
			put(dir, 'said', build_error(dir))
			exit(0)
		}
		os.wait()
		assert os.read_file('${dir}/said')! == '${dir}/dist/.part/${app}: ${why}'
		assert os.ls('${dir}/dist')!.sorted() == before
		assert os.read_file('${dir}/dist/index.html')! == page
	}
}

// moves is what the system says of a folder that it watches: `+name` came, and `-name` went.
fn moves(watched i32) []string {
	text, _ := os.fd_read(watched, 10_000)
	said := text.bytes()
	mut seen := []string{}
	for i := 0; i < said.len; {
		// four numbers (the second is what happened, the last how long the name is) and the name
		what := binary.little_endian_u32_at(said, i + 4)
		end := i + 16 + int(binary.little_endian_u32_at(said, i + 12))
		name := said[i + 16..end].bytestr().trim_right('\0')
		seen << if what & u32(C.IN_MOVED_TO) != 0 { '+' + name } else { '-' + name }
		i = end
	}
	return seen
}

fn test_the_page_comes_last_and_not_beside_the_br_of_the_one_before() {
	$if linux {
		dir := comes_with('in-order', {})
		bundle.build(dir, release: true)!
		watched := C.inotify_init()
		C.inotify_add_watch(watched, '${dir}/dist'.str, u32(C.IN_MOVED_TO) | u32(C.IN_DELETE))
		b := bundle.build(dir)!
		seen := moves(watched)
		os.fd_close(watched)
		mut first := b.names().filter(it != 'index.html').map('+' + it)
		first << ['-index.html.gz', '-index.html.br', '+index.html']
		assert seen[..first.len] == first
		assert seen[first.len..].len > 0 && seen[first.len..].all(it.starts_with('-'))
	}
}

fn test_one_build_at_a_time_has_the_folder() {
	dir := comes_with('in-turns', {})
	bundle.build(dir)!
	if os.fork() == 0 {
		folder := os.open('${dir}/dist')!
		C.flock(folder.fd, C.LOCK_EX)
		put(dir, 'taken', '')
		time.sleep(300 * time.millisecond)
		put(dir, 'given', '')
		exit(0)
	}
	for !os.exists('${dir}/taken') {
		time.sleep(time.millisecond)
	}
	bundle.build(dir)!
	assert os.exists('${dir}/given')
	os.wait()
}

fn test_a_release_with_no_node_has_no_br_and_says_so() {
	dir := comes_with('no-node', {})
	path := os.getenv('PATH')
	os.setenv('PATH', dir, true)
	b := bundle.build(dir, release: true)!
	os.setenv('PATH', path, true)
	assert b.meta.warnings.len == 1 && b.meta.warnings[0].starts_with('warning: only .gz files, no .br, ')
	assert b.meta.wasm_opt_level == '' && !b.meta.names_stripped // the module is not of this build
	assert b.has(b.find('core.*.wasm')!.name + '.gz') && !b.has(b.find('core.*.wasm')!.name + '.br')
	assert os.exists('${dir}/dist/index.html')
}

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

// --- the server ----------------------------------------------------------------

fn get(mut site serve.Site, path string) string {
	mut out := []u8{}
	site.respond('GET ${path} HTTP/1.1\r\nHost: x\r\n\r\n'.bytes(), mut out) or { panic(err) }
	return out.bytestr()
}

fn test_the_server_takes_up_a_new_build() {
	dir := comes_with('served', {
		'src/styles.css': 'p { color: red }'
	})
	old := bundle.build(dir)!.find('app.*.css')!.name
	mut site := serve.site('${dir}/dist')!
	assert get(mut site, '/${old}').ends_with('p { color: red }')
	put(dir, 'src/styles.css', 'p { color: blue }')
	new := bundle.build(dir)!.find('app.*.css')!.name
	assert new != old
	assert get(mut site, '/').contains(new)
	assert get(mut site, '/${new}').ends_with('p { color: blue }')
	assert get(mut site, '/${old}').starts_with('HTTP/1.1 404')
	// also when only the page is another
	put(dir, 'index.html', '<head><title>mine</title></head><p id="app"></p>')
	bundle.build(dir)!
	assert get(mut site, '/').contains('<title>mine</title>')
	// with the same page nothing is read again: a build may be half way through its files
	os.rm('${dir}/dist/${new}')!
	assert get(mut site, '/${new}').ends_with('p { color: blue }')
	// an address of the app is no file, unless there is a dot in it: router.encode() has none
	assert get(mut site, '/recipes/${router.encode('v1.2')}?q=1').contains('<title>mine</title>')
	assert get(mut site, '/recipes/v1.2').starts_with('HTTP/1.1 404')
	// a folder that no build wrote, and one that is not there
	put(dir, 'files/a.txt', 'just a file')
	mut files := serve.site('${dir}/files')!
	assert get(mut files, '/a.txt').ends_with('just a file')
	serve.site('${dir}/nope') or { return }
	assert false, 'a site with no folder'
}

fn test_the_server_wants_a_port_of_its_own() {
	dir := comes_with('port', {})
	bundle.build(dir)!
	// as another server of vanilla has it, which would share it
	taken := socket.create_server_socket(0)!
	port := socket.local_port(taken)
	serve.run('${dir}/dist', port) or {
		assert err.msg() == 'port ${port} has another server: say another one with --port'
		return
	}
}

fn test_the_server_starts_again_with_the_page_still_open() {
	dir := comes_with('again', {})
	bundle.build(dir)!
	// a server that ended, and a browser that did not close its connection yet
	first := socket.create_server_socket(0)!
	port := socket.local_port(first)
	mut browser := net.dial_tcp('127.0.0.1:${port}')!
	os.fd_close(C.accept(first, unsafe { nil }, unsafe { nil }))
	os.fd_close(first)
	child := os.fork()
	if child == 0 {
		serve.run('${dir}/dist', port) or { put(dir, 'said', err.msg()) }
		exit(0)
	}
	mut is_there := false
	for !is_there && !os.exists('${dir}/said') {
		time.sleep(5 * time.millisecond)
		if mut c := net.dial_tcp('127.0.0.1:${port}') {
			c.close()!
			is_there = true
		}
	}
	C.kill(child, C.SIGKILL)
	os.wait()
	browser.close()!
	assert is_there
}

// --- what is compiled ----------------------------------------------------------

// can_compile reports whether there is a wasi-sdk, and says so if there is none.
fn can_compile(what string) bool {
	sdk := os.getenv_opt('WASI_SDK') or { '/opt/wasi-sdk' }
	if os.exists(os.join_path(sdk, 'bin', 'clang')) {
		return true
	}
	eprintln('${what}: not checked, there is no wasi-sdk at ${sdk}')
	return false
}

fn holds(b Bundle, text string) bool {
	return b.text(b.find('core.*.wasm') or { panic(err) }.name) or { panic(err) }.contains(text)
}

fn test_a_folder_of_components_is_all_it_takes() {
	if !can_compile(@FN) {
		return
	}
	dir := app('whole', hello)
	put(dir, 'src/store/store.v', "module store\n\n@[export: 'refresh']\npub fn refresh() {\n\tprintln('again')\n}\n")
	put(dir, 'src/more.v', 'module main\n\nimport os\nimport store\n\n#flag -I @DIR/c\n#flag -DSCALE=2\n#flag @DIR/c/scaled.c\n#include "scaled.h"\n\nfn C.scaled(x int) int\n\n@[export: \'more\']\nfn more() int {\n\tstore.refresh()\n\treturn C.scaled(os.args.len)\n}\n\nfn never_called() {\n\tprintln(\'nobody asks for this\')\n}\n')
	put(dir, 'src/c/scaled.h', '#include <stdio.h>\nint scaled(int x);\n')
	put(dir, 'src/c/scaled.c', '#include "scaled.h"\nint scaled(int x) { fputs("scaled", stdout); return x * SCALE; }\n')
	put(dir, 'src/native_notd_wasm_browser.v', "module main\n\n@[export: 'native']\nfn native() {}\n")
	// V finds the module vcsr with the one that builds, not where the user has his modules. And
	// the options that he has for the C of his system are not for this
	modules := os.getenv('VMODULES')
	os.setenv('VMODULES', dir, true)
	os.setenv('CFLAGS', '-march=native', true)
	os.setenv('LDFLAGS', '-Wl,--as-needed', true)
	quick := bundle.build(dir)!
	os.setenv('VMODULES', modules, true)
	assert quick.meta.root == 'Hello' && quick.meta.wasm_opt_level == 'O0'
		&& !quick.meta.names_stripped
	assert quick.names().len == 4 // core, app.js, the page and the manifest
	core := quick.find('core.*.wasm')!
	assert core.imports_module('env') && core.imports_module('wasi_snapshot_preview1')
	assert os.read_bytes('${dir}/dist/${core.name}')! == quick.bytes(core.name)!
	assert holds(quick, 'Hello__view')
	// a release is smaller, has no names of functions, and comes compressed
	put(dir, 'index.html', '<head></head><main id=app></main>')
	put(dir, 'src/loader.js', 'a file of the app, and not what loads it')
	small := bundle.build(dir, release: true)!
	assert small.text(small.find('app.*.js')!.name)!.contains('export async function boot(')
	assert small.meta.wasm_opt_level == 'Oz' && small.meta.names_stripped
	assert !holds(small, 'Hello__view')
	name := small.find('core.*.wasm')!.name
	assert small.bytes(name)!.len < quick.bytes(core.name)!.len
	assert small.bytes(name)!.len < 53_000 // with -Os it is 54 KB, and 51 KB with -Oz
	assert small.bytes(name + '.gz')!.len < small.bytes(name)!.len
	assert !os.exists('${dir}/dist/${core.name}')
	// the page can call what the app exports, and what nothing uses is not there
	for called in ['_vinit', 'boot', 'refresh', 'more', 'memory', '__indirect_function_table'] {
		assert holds(small, [u8(called.len)].bytestr() + called), called
	}
	assert holds(small, 'again') && !holds(small, 'nobody asks for this')
	// nothing is left of the work
	assert !os.ls(os.temp_dir())!.any(it.starts_with('vcsr_${os.getpid()}'))
}

fn test_a_release_is_what_v_makes_for_production() {
	if !can_compile(@FN) {
		return
	}
	dir := app('production', hello)
	put(dir, 'src/cities.txt', 'Recife, Olinda')
	put(dir, 'src/more.v', "module main\n\nconst cities = \$embed_file('cities.txt')\n\n@[export: 'more']\nfn more() int {\n\t\$if prod {\n\t\tprintln('for everybody')\n\t} \$else {\n\t\tprintln('for who writes it')\n\t}\n\tassert cities.len > 0, 'a file with nothing'\n\treturn cities.to_bytes().len\n}\n")
	made := bundle.build(dir, release: true)!
	assert holds(made, 'Recife, Olinda') && holds(made, 'for everybody')
	assert !holds(made, 'for who writes it') && !holds(made, 'a file with nothing')
	// V would look for the file when the page asks for it
	assert build_error(dir) == 'there is an `\$embed_file`, and V only puts the file in the module in a release: build it with --release'
	put(dir, 'src/more.v', os.read_file('${dir}/src/more.v')!.replace("\$embed_file('cities.txt')", "'Recife, Olinda'").replace('cities.to_bytes().len',
		'cities.len'))
	quick := bundle.build(dir)!
	assert holds(quick, 'for who writes it') && holds(quick, 'a file with nothing')
	assert !holds(quick, 'for everybody') && quick.meta.warnings == []
	// what V has to say of it is said, and is an error in a release, as V has it
	put(dir, 'src/more.v', "module main\n\n@[export: 'more']\nfn more() int {\n\tunused := 1\n\treturn 2\n}\n")
	warned := bundle.build(dir)!.meta.warnings
	assert warned.len == 1 && warned[0].contains('more.v:5:2: warning: unused variable: `unused`')
	assert !warned[0].contains('Generated')
	bundle.build(dir, release: true) or {
		assert err.msg().contains('more.v:5:2: error: unused variable: `unused`')
		return
	}
	assert false, 'a release with a warning'
}

fn test_a_page_with_no_boot_is_an_error_of_the_build() {
	if !can_compile(@FN) {
		return
	}
	dir := app('no-boot', hello)
	put(dir, 'src/start.v', "module main\n\n@[if never ?]\n@[export: 'boot']\nfn start() {}\n")
	err := build_error(dir)
	assert err.starts_with('clang failed:\n') && err.contains('boot')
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
	put(dir, 'app.json', '{"routes": [{"path": "/", "component": "Hello"}, {"path": "/bye", "component": "Bye", "lazy": true}]}')
	b := bundle.build(dir)!
	assert b.meta.root == 'Routes' && b.names().len == 4
	assert holds(b, 'Hello__view') && holds(b, 'Bye__view')
	assert b.meta.prefetch_routes.len == 0
	assert b.meta.warnings == ['warning: "lazy" in app.json does nothing yet: every page is in the one module']
}

fn test_what_is_missing_when_there_is_no_wasi_sdk() {
	dir := app('no-sdk', hello)
	sdk := os.getenv_opt('WASI_SDK')
	os.setenv('WASI_SDK', dir, true)
	err := build_error(dir)
	if path := sdk {
		os.setenv('WASI_SDK', path, true)
	} else {
		os.unsetenv('WASI_SDK')
	}
	assert err.starts_with('there is no wasi-sdk at ${dir}: get one from https://')
}

// V 0.5.3 has no closures that capture in the browser, and a newer V has
fn test_a_closure_works_or_is_an_error_of_the_build() {
	if !can_compile(@FN) {
		return
	}
	dir := app('closure', hello)
	put(dir, 'src/more.v', "module main\n\nstruct Sum {\nmut:\n\tn int\n}\n\nfn (mut s Sum) change(f fn (n int) int) {\n\ts.n = f(s.n)\n}\n\nfn (mut s Sum) add(x int) {\n\tif x > 100 {\n\t\treturn\n\t}\n\ts.change(fn [x] (n int) int {\n\t\treturn n + x\n\t})\n}\n\n@[export: 'more']\nfn more() int {\n\tmut s := Sum{}\n\ts.add(2)\n\treturn s.n\n}\n")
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
	os.rm('${dir}/src/more.v')!
	put(dir, 'index.html', '<head></head><body><p id="apple"></p><p id=apple></p></body>')
	assert build_error(dir) == '${dir}/index.html: the app goes in the element with id="app", and there is none'
	assert os.ls('${dir}/dist')!.sorted() == before
}
