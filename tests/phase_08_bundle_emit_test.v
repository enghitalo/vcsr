// Phase 08 — the bundle: what `vcsr build` puts in dist/ once the module is compiled (bundle/).
// The module here is an empty one, so this takes no wasi-sdk. Phase 20 compiles.
module main

import os
import compress.gzip
import crypto.sha256
import vcsr.bundle { Bundle }
import vcsr.toolchain

const apps = os.join_path(os.temp_dir(), 'vcsr_phase_08_${os.getpid()}')
const empty = '\0asm\x01\0\0\0'

fn testsuite_end() {
	os.rmdir_all(apps) or {}
}

// app writes the files of an app and returns its folder.
fn app(name string, files map[string]string) string {
	dir := os.join_path(apps, name)
	os.mkdir_all(dir) or { panic(err) }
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

fn pack(dir string, opt bundle.BuildOpt) !Bundle {
	return bundle.pack(dir, toolchain.Module{ wasm: empty.bytes(), root: 'App' }, opt)
}

// page is the index.html of the bundle, or what the error says.
fn page(dir string) string {
	return pack(dir) or { return err.msg() }.text('index.html') or { err.msg() }
}

fn test_a_bundle_is_a_page_and_what_it_loads() {
	dir := app('whole', {
		'app.json':       '{"name": "Salt & <b>Pepper</b>"}'
		'src/styles.css': 'p { color: red }'
	})
	b := pack(dir)!
	core, css, js := b.find('core.*.wasm')!, b.find('app.*.css')!, b.find('app.*.js')!
	assert b.root == 'App' && b.warnings.len == 0
	assert b.names() == [core, css, js, 'manifest.json', 'index.html']
	assert b.text('index.html')! == '<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <link rel="icon" href="data:,">
  <title>Salt &amp; &lt;b&gt;Pepper&lt;/b&gt;</title>
  <link rel="preload" href="/${core}" as="fetch" type="application/wasm" crossorigin>
  <link rel="stylesheet" href="/${css}">
  <script type="module" src="/${js}"></script>
</head>
<body>
  <div id="app"></div>
</body>
</html>
'
	assert b.text(core)! == empty && b.text(css)! == 'p { color: red }'
	host := os.read_file(os.join_path(os.dir(@DIR), 'runtime', 'vcsr_host.js'))!
	assert b.text(js)! == "${host}\nboot(new URL('${core}', import.meta.url));\n"
	for name in b.names() {
		assert os.read_file('${dir}/dist/${name}')! == b.text(name)!, name
	}
}

fn test_a_file_that_is_not_in_the_bundle_is_an_error() {
	b := pack(app('nothing', {}))!
	b.bytes('app.css') or {
		assert err.msg() == 'there is no app.css in the bundle'
		return
	}
	assert false
}

// a server may be reading: the page of before loads files that are there until the last one of
// the next build is
fn test_the_page_is_written_last() {
	dir := app('last', {})
	before := pack(dir)!.text('index.html')!
	put(dir, 'src/styles.css', 'p { color: red }')
	in_the_way := '${dir}/dist/manifest.json.${os.getpid()}.part' // where the manifest is written
	os.mkdir(in_the_way)!
	if _ := pack(dir) {
		assert false, 'the manifest was written'
	}
	assert os.read_file('${dir}/dist/index.html')! == before
	os.rmdir(in_the_way)!
	assert pack(dir)!.text('index.html')! != before
}

fn test_an_app_needs_no_name_and_no_styles() {
	b := pack(app('plain', {}))!
	assert b.text('index.html')!.contains('<title>plain</title>')
	assert b.names().len == 4 && !b.text('index.html')!.contains('stylesheet')
}

// so a browser can keep a file for good: another content is another name
fn test_a_name_has_the_hash_of_what_is_in_the_file() {
	dir := app('hashes', {
		'src/styles.css': 'p { color: red }'
	})
	b := pack(dir)!
	for pattern in ['core.*.wasm', 'app.*.css', 'app.*.js'] {
		name := b.find(pattern)!
		assert name.split('.')[1] == sha256.sum(b.bytes(name)!).hex()[..6], name
	}
}

fn test_a_page_of_its_own_gets_the_tags_at_the_end_of_its_head() {
	dir := app('own-page', {
		'index.html': '<!doctype html>\n<!-- a --><!-- </head> -->\n<HEAD>\n  <title>mine</title>\n </HEAD>\n<body><b id=app>…</b></body>\n'
	})
	b := pack(dir)!
	assert b.text('index.html')! == '<!doctype html>\n<!-- a --><!-- </head> -->\n<HEAD>\n  <title>mine</title>
  <link rel="preload" href="/${b.find('core.*.wasm')!}" as="fetch" type="application/wasm" crossorigin>
  <script type="module" src="/${b.find('app.*.js')!}"></script>
 </HEAD>\n<body><b id=app>…</b></body>\n'
	put(dir, 'index.html', '<head><title>x</title></head><body id="app"></body>')
	assert page(dir).contains('<title>x</title>  <link rel="preload"')
	put(dir, 'index.html', '<!-- </head> --><body id="app"></body>')
	assert page(dir) == '${dir}/index.html: the tags that load the app go before </head>, and there is none'
	put(dir, 'index.html', '<!-- </head>')
	assert page(dir) == '${dir}/index.html: the tags that load the app go before </head>, and there is none'
}

fn test_the_page_has_a_place_for_the_app() {
	dir := app('place', {
		'index.html': '<head></head><body><p id="apple"></p><p id=apple></p></body>'
	})
	assert page(dir) == '${dir}/index.html: the app goes in the element with id="app", and there is none'
	assert !os.exists('${dir}/dist') // an error leaves what was there
	// but for an app that starts the page itself
	bundle.pack(dir, toolchain.Module{ wasm: empty.bytes() })!
}

fn test_a_release_has_each_file_compressed() {
	dir := app('release', {
		'src/styles.css': 'p { color: red }\n'.repeat(100)
	})
	b := pack(dir, release: true)!
	files := [b.find('core.*.wasm')!, b.find('app.*.css')!, b.find('app.*.js')!]
	for name in files {
		assert gzip.decompress(b.bytes(name + '.gz')!)! == b.bytes(name)!, name
	}
	css := files[1]
	assert b.bytes(css + '.gz')!.len < b.bytes(css)!.len / 10
	if !os.exists_in_system_path('node') {
		eprintln('${@FN}: the .br are not checked, there is no node')
		return
	}
	for name in files {
		plain := os.exec(['node', '-e',
			"process.stdout.write(require('zlib').brotliDecompressSync(require('fs').readFileSync(process.argv[1])))",
			'${dir}/dist/${name}.br'])
		assert plain.output == b.text(name)!, name
	}
	assert b.bytes(css + '.br')!.len < b.bytes(css)!.len / 10 && b.warnings.len == 0
	assert b.names().len == 3 * 3 + 2
}

fn test_a_release_with_no_node_has_no_br_and_says_so() {
	dir := app('no-node', {})
	path := os.getenv('PATH')
	os.setenv('PATH', dir, true)
	b := pack(dir, release: true)!
	os.setenv('PATH', path, true)
	assert b.warnings.len == 1 && b.warnings[0].starts_with('only .gz files, no .br, ')
	core := b.find('core.*.wasm')!
	assert b.has(core + '.gz') && !b.has(core + '.br')
	assert os.exists('${dir}/dist/index.html')
}

fn test_a_build_removes_what_the_one_before_left_and_nothing_else() {
	dir := app('stale', {
		'src/styles.css': 'p { color: red }'
	})
	first := pack(dir, release: true)!
	theirs := ['mine.txt', 'core.js', 'core.notes.md', 'core.abcdeg.wasm', 'core.abcdef0.wasm',
		'photo.abcdef.png']
	for name in theirs {
		put(dir, 'dist/${name}', 'of the user')
	}
	put(dir, 'src/styles.css', 'p { color: blue }')
	second := pack(dir)!
	mut expected := second.names()
	expected << theirs
	assert os.ls('${dir}/dist')!.sorted() == expected.sorted()
	assert first.find('app.*.css')! != second.find('app.*.css')!
}
