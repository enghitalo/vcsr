// Phase 09 — a bundle on a server: vanilla's static_assets gives dist/ to the browser as it is,
// dist/manifest.json tells another server what it has to know (bundle/manifest.v), and `vcsr
// serve` takes up a new build (serve/).
module main

import os
import crypto.sha256
import encoding.base64
import enghitalo.vanilla.static_assets
import vcsr.bundle { Bundle }
import vcsr.router { Route }
import vcsr.serve
import vcsr.toolchain

const apps = os.join_path(os.temp_dir(), 'vcsr_phase_09_${os.getpid()}')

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

fn pack(dir string, opt bundle.BuildOpt) Bundle {
	made := toolchain.Module{
		wasm: '\0asm\x01\0\0\0'.bytes()
		root: 'App'
	}
	return bundle.pack(dir, made, opt) or { panic(err) }
}

fn request(path string, header string) []u8 {
	return 'GET ${path} HTTP/1.1\r\nHost: x\r\n${header}\r\n'.bytes()
}

// what the manifest says of a file is what the server and the file say
fn test_the_manifest_is_true() {
	dir := app('manifest', {
		'src/styles.css': 'p { color: red }'
		'app.json':       '{"routes": [{"path": "/", "component": "Home"}, {"path": "/a \\"b\\" & <c>/:id", "component": "Página"}]}'
	})
	b := pack(dir, release: true)
	m := bundle.read_manifest('${dir}/dist')!
	assert m.spa_fallback == 'index.html'
	assert m.routes == [Route{'/', 'Home'}, Route{'/a "b" & <c>/:id', 'Página'}]
	files := b.names().filter(!it.ends_with('.gz') && !it.ends_with('.br') && it != 'manifest.json')
	assert m.entries.map(it.name).sorted() == files.sorted() && files.len == 4
	server := static_assets.new(root: '${dir}/dist')!
	for e in m.entries {
		answer := server.respond(request('/${e.name}', ''))!.bytestr()
		head, body := answer.split_once('\r\n\r\n') or { panic(answer) }
		assert head.starts_with('HTTP/1.1 200 '), e.name
		assert head.contains('\r\nContent-Type: ${e.content_type}\r\n'), e.name
		assert head.contains('immutable') == e.immutable, e.name
		assert body.bytes() == b.bytes(e.name)!, e.name
		assert e.integrity == 'sha256-' + base64.encode(sha256.sum(body.bytes())), e.name
	}
	assert m.entries.filter(!it.immutable).map(it.name) == ['index.html']
}

fn test_a_folder_with_no_manifest_says_so() {
	bundle.read_manifest(apps) or {
		assert err.msg().contains('manifest.json')
		return
	}
	assert false, 'a manifest from nowhere'
}

fn test_a_manifest_that_is_no_json_says_which_one() {
	dir := app('broken', {
		'manifest.json': '{'
	})
	bundle.read_manifest(dir) or {
		assert err.msg().starts_with('${dir}/manifest.json: ')
		return
	}
	assert false
}

fn test_a_server_has_to_know_nothing_of_a_bundle() {
	dir := app('served-as-is', {})
	b := pack(dir, release: true)
	server := static_assets.new(root: '${dir}/dist')!
	home := server.respond(request('/', ''))!.bytestr()
	assert home.contains('Cache-Control: no-cache\r\n')
	assert home.ends_with(b.text('index.html')!)
	// an address of the app is the page, and a file that is not there is not
	assert server.respond(request('/songs/1', ''))!.bytestr() == home
	assert server.respond(request('/core.000000.wasm', ''))!.bytestr().starts_with('HTTP/1.1 404 ')
	js := b.find('app.*.js')!
	for encoding, ext in {
		'gzip': '.gz'
		'br':   '.br'
	} {
		answer := server.respond(request('/${js}', 'Accept-Encoding: ${encoding}\r\n'))!
		if !b.has(js + ext) {
			eprintln('${@FN}: ${ext} is not checked, there is no node')
			continue
		}
		assert answer.bytestr().contains('Content-Encoding: ${encoding}\r\n')
		assert answer#[-b.bytes(js + ext)!.len..] == b.bytes(js + ext)!
	}
}

// --- vcsr serve -----------------------------------------------------------------

fn get(mut site serve.Site, path string) string {
	mut out := []u8{}
	site.respond(request(path, ''), mut out) or { panic(err) }
	return out.bytestr()
}

fn test_the_server_takes_up_a_new_build() {
	dir := app('served', {
		'src/styles.css': 'p { color: red }'
	})
	old := pack(dir).find('app.*.css')!
	mut site := serve.site('${dir}/dist')!
	assert get(mut site, '/${old}').ends_with('p { color: red }')
	put(dir, 'src/styles.css', 'p { color: blue }')
	new := pack(dir).find('app.*.css')!
	assert new != old
	assert get(mut site, '/').contains(new)
	assert get(mut site, '/${new}').ends_with('p { color: blue }')
	assert get(mut site, '/${old}').starts_with('HTTP/1.1 404')
	// also when only the page is another
	put(dir, 'index.html', '<head><title>mine</title></head><p id="app"></p>')
	pack(dir)
	assert get(mut site, '/').contains('<title>mine</title>')
}

// The page is the last that a build writes, so with the page of before there is all that it
// loads, also while the files of the next one come and go.
fn test_the_server_has_a_whole_build_while_the_next_one_is_written() {
	dir := app('half', {
		'src/styles.css': 'p { color: red }'
	})
	css := pack(dir).find('app.*.css')!
	mut site := serve.site('${dir}/dist')!
	os.rm('${dir}/dist/${css}')!
	put(dir, 'dist/app.abcdef.css', 'p { color: blue }')
	assert get(mut site, '/${css}').ends_with('p { color: red }')
	assert get(mut site, '/app.abcdef.css').starts_with('HTTP/1.1 404')
	put(dir, 'dist/index.html', 'the next one')
	assert get(mut site, '/').ends_with('the next one')
	assert get(mut site, '/app.abcdef.css').ends_with('p { color: blue }')
	// and it does not read them all again until there is another page
	put(dir, 'dist/app.fedcba.css', 'p { color: green }')
	assert get(mut site, '/app.fedcba.css').starts_with('HTTP/1.1 404')
}

fn test_the_server_gives_the_files_of_any_folder() {
	dir := app('files', {
		'a.txt': 'just a file'
	})
	mut files := serve.site(dir)!
	assert get(mut files, '/a.txt').ends_with('just a file')
	serve.site('${dir}/nope') or { return }
	assert false, 'a site with no folder'
}
