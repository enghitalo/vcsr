// Phase 08 + 10 — Bundle emission and the end-to-end build.
//
// build() turns an app into a dist/ to serve: index.html, the module (core.wasm) and the
// script that runs it (app.js), all but the page with a hash of what is in them in their
// names, and in a release a .gz and a .br beside each. vanilla's http_server.static_assets
// serves it as it is (phase 10).
//
// The module is compiled from the components in <app>/src (see toolchain). An app that has
// none there comes with its module compiled, in <app>/build.
module bundle

import os
import crypto.sha256
import compress.gzip
import x.json2
import vcsr.router { Route }
import vcsr.css
import vcsr.toolchain

$if !windows {
	#include <sys/file.h>
}

fn C.flock(fd i32, operation i32) i32

// Meta records build-level decisions queried by tests/tooling.
pub struct Meta {
pub:
	root            string   // the component that the page starts with ('' if the app starts itself)
	wasm_opt_level  string   // what the module was compiled with: 'Oz' (size) in a release, else 'O0'
	names_stripped  bool     // no names of functions in it
	prefetch_routes []string // lazy route names, prefetchable on intent
	warnings        []string
}

// Asset is one emitted file's handle: its name plus (for wasm) the module
// namespaces it imports.
pub struct Asset {
pub:
	name        string
	import_mods []string
}

// imports_module reports whether this (wasm) asset imports from module `m`.
pub fn (a &Asset) imports_module(m string) bool {
	return m in a.import_mods
}

@[params]
pub struct BuildOpt {
pub:
	release bool // compiled for size and compressed; else in the least time
}

// Bundle is the in-memory result of a build: every emitted file plus metadata.
pub struct Bundle {
pub:
	meta Meta
mut:
	files   map[string][]u8 // name -> bytes, in the order they were written
	symbols []string        // reachable component symbols (post dead-code-elim)
}

// text returns an asset's bytes as a string.
pub fn (b &Bundle) text(name string) !string {
	if data := b.files[name] {
		return data.bytestr()
	}
	return error('bundle: no asset "${name}"')
}

// bytes returns an asset's raw bytes.
pub fn (b &Bundle) bytes(name string) ![]u8 {
	if data := b.files[name] {
		return data
	}
	return error('bundle: no asset "${name}"')
}

// names are those of every file, in the order they were written.
pub fn (b &Bundle) names() []string {
	return b.files.keys()
}

// has reports whether an asset with this exact name was emitted.
pub fn (b &Bundle) has(name string) bool {
	return name in b.files
}

// has_symbol reports whether a component symbol survived dead-route elimination.
pub fn (b &Bundle) has_symbol(sym string) bool {
	return sym in b.symbols
}

// find returns the first emitted asset whose name matches the glob (`*` matches
// any run of characters), or an error if none matches.
pub fn (b &Bundle) find(pattern string) !Asset {
	for name, data in b.files {
		if glob_match(pattern, name) {
			return Asset{
				name:        name
				import_mods: wasm_import_modules(data)
			}
		}
	}
	return error('bundle: no asset matching "${pattern}"')
}

// --- the build ---------------------------------------------------------------

// AppSpec is what app.json says, if there is one.
struct AppSpec {
	name   string
	routes []Route
	styles map[string]string
}

// Core is the module of an app.
struct Core {
	bytes    []u8
	compiled bool   // from the components in src/
	root     string // the component that the page starts with, or '' if the app starts itself
	said     string // what V said of them: its warnings
}

// build makes the bundle of the app in the folder `dir`: on disk, in <dir>/dist, and in memory.
pub fn build(dir string, opt BuildOpt) !Bundle {
	app := load_app(dir)!
	router.plan(app.routes)! // validate the route table (phase 06)
	core := core_of(dir, app, opt.release)!
	mut files := map[string][]u8{}

	// the module, and one more for each lazy route of an app that comes with them
	core_name := hashed('core', 'wasm', core.bytes)
	files[core_name] = core.bytes
	mut tags := [
		'<link rel="preload" href="/${core_name}" as="fetch" type="application/wasm" crossorigin>',
	]
	mut route_names := []string{}
	for seg in lazy_names(app.routes) {
		data := os.read_bytes(os.join_path(dir, 'build', 'route-${seg}.wasm'))!
		route_names << hashed('route-${seg}', 'wasm', data)
		files[route_names.last()] = data
	}

	// app.css, the styles of the whole page. Those of a component are in the module, which
	// adds them.
	css_data := page_css(dir, app)!.bytes()
	if css_data.len > 0 {
		name := hashed('app', 'css', css_data)
		files[name] = css_data
		tags << '<link rel="stylesheet" href="/${name}">'
	}

	// app.js, the browser side of the module and the call that starts it. An app that comes
	// with its module can come with its own, src/loader.js.
	own_loader := os.join_path(dir, 'src', 'loader.js')
	js_data := if !core.compiled && os.exists(own_loader) {
		os.read_file(own_loader)!.replace('__CORE_WASM__', '/${core_name}').bytes()
	} else {
		(toolchain.host_js.to_string() +
			"\nboot(new URL('${core_name}', import.meta.url));\n").bytes()
	}
	js_name := hashed('app', 'js', js_data)
	files[js_name] = js_data
	tags << '<script type="module" src="/${js_name}"></script>'

	html := page(dir, app.name, tags, core.root != '')!.bytes()
	mut entries := ['index.html']
	entries << files.keys()
	files['manifest.json'] = build_manifest(entries.map(manifest_entry(it)), route_names).bytes()
	files['index.html'] = html
	mut warnings := []string{}
	if core.said != '' {
		warnings << core.said
	}
	warnings << publish(os.join_path(dir, 'dist'), mut files, opt.release)!

	return Bundle{
		meta:    Meta{
			root:            core.root
			wasm_opt_level:  if core.compiled {
				if opt.release { 'Oz' } else { 'O0' }
			} else {
				''
			}
			names_stripped:  core.compiled && opt.release
			prefetch_routes: lazy_names(app.routes)
			warnings:        warnings
		}
		files:   files
		symbols: reachable_components(app.routes)
	}
}

// core_of compiles the components in <dir>/src. An app that has none comes with its module,
// <dir>/build/core.wasm.
fn core_of(dir string, app AppSpec, release bool) !Core {
	src := os.join_path(dir, 'src')
	if toolchain.components_in(src).len == 0 {
		prebuilt := os.join_path(dir, 'build', 'core.wasm')
		if os.exists(prebuilt) {
			return Core{
				bytes: os.read_bytes(prebuilt)!
			}
		}
		if toolchain.components_in(dir).len > 0 {
			return error('${dir} is where the components are: build the folder of the app, the one around it')
		}
		return error('there is nothing to build in ${dir}: components go in ${src}, a name.v and a name.html each')
	}
	if app.routes.len > 1 || app.routes.any(it.path != '/' || it.lazy) {
		return error('${dir}/app.json: from src/, "routes" is only the component that the page starts with so far: [{"path": "/", "component": "Name"}]')
	}
	first := if app.routes.len > 0 { app.routes[0].component } else { '' }
	made := toolchain.compile_wasm(src, release: release, root: first)!
	return Core{
		bytes:    made.wasm
		compiled: true
		root:     made.root
		said:     made.said
	}
}

// page_css is the stylesheet of the page: src/styles.css as it is, or else what app.json gives
// for each component, scoped to it.
fn page_css(dir string, app AppSpec) !string {
	own := os.join_path(dir, 'src', 'styles.css')
	if os.exists(own) {
		return os.read_file(own)!
	}
	mut scoped := []css.ScopedCss{}
	for comp, style in app.styles {
		scoped << css.scope(comp, style)!
	}
	return if scoped.len > 0 { css.bundle(scoped).text } else { '' }
}

// --- files -------------------------------------------------------------------

// publish puts `files` in the folder `out`, all of them or, if there is an error, none: they are
// written to a folder in it, and moved when all are there, the page last, as a server may be
// reading. Then what the build before had and this one has not goes away. A `release` has
// each file compressed too, which it adds to `files`. It returns what there is to tell.
fn publish(out string, mut files map[string][]u8, release bool) ![]string {
	os.mkdir_all(out)!
	mut folder := os.File{}
	$if !windows {
		folder = os.open(out)!
		C.flock(folder.fd, C.LOCK_EX) // another build of the app waits until this one closes it
	}
	part := os.join_path(out, '.part')
	os.rmdir_all(part) or {} // of a build that was stopped in the middle
	defer {
		os.rmdir_all(part) or {}
		folder.close()
	}
	os.mkdir(part)!
	for name, data in files {
		write(part, name, data)!
	}
	warnings := if release { compress(part, mut files)! } else { []string{} }
	gone := listed(out).filter(it !in files)
	for name in files.keys().filter(it != 'index.html') {
		os.mv(os.join_path(part, name), os.join_path(out, name))!
	}
	// a server that finds the .br of the page before beside this one would give that
	for name in gone.filter(it.starts_with('index.html.')) {
		os.rm(os.join_path(out, name)) or {}
	}
	os.mv(os.join_path(part, 'index.html'), os.join_path(out, 'index.html'))!
	for name in gone {
		os.rm(os.join_path(out, name)) or {}
	}
	return warnings
}

// is_build reports whether what is in the folder is what a build wrote there.
pub fn is_build(folder string) bool {
	return listed(folder).len > 0
}

// listed is what the build before put in the folder `out`, as its manifest says. Nothing else
// that is there is vcsr's to remove.
fn listed(out string) []string {
	text := os.read_file(os.join_path(out, 'manifest.json')) or { return [] }
	manifest := json2.decode[json2.Any](text) or { return [] }
	mut names := ['manifest.json.gz', 'manifest.json.br']
	for entry in (manifest.as_map()['entries'] or { return [] }).as_array() {
		name := (entry.as_map()['name'] or { continue }).str()
		if name == os.file_name(name) {
			names << [name, name + '.gz', name + '.br']
		}
	}
	return names
}

fn write(folder string, name string, data []u8) ! {
	path := os.join_path(folder, name)
	os.write_file_array(path, data)!
	// a disk that is full by the end of it is no error to V
	if os.file_size(path) != data.len {
		return error('${path}: the disk took ${os.file_size(path)} of its ${data.len} bytes')
	}
}

// compress writes a .gz and a .br beside each of `files`, in `folder`, and adds them to it. The
// .br are of node, if there is one: V has brotli too, but only where the library of it is.
fn compress(folder string, mut files map[string][]u8) ![]string {
	names := files.keys()
	for name in names {
		files[name + '.gz'] = gzip.compress(files[name])!
		write(folder, name + '.gz', files[name + '.gz'])!
	}
	mut args := ['node', '-e', brotli_js]
	args << names.map(os.join_path(folder, it))
	res := os.exec(args)
	if res.exit_code != 0 {
		return ['warning: only .gz files, no .br, which take node to write: ${res.output.trim_space()}']
	}
	for name in names {
		files[name + '.br'] = os.read_bytes(os.join_path(folder, name + '.br'))!
	}
	return []
}

const brotli_js = "const { brotliCompressSync } = require('node:zlib');
const { readFileSync, writeFileSync } = require('node:fs');
for (const path of process.argv.slice(1)) writeFileSync(path + '.br', brotliCompressSync(readFileSync(path)));"

// hashed is the name of a file with the hash of what is in it: core.9f3a1c.wasm.
fn hashed(name string, ext string, data []u8) string {
	return '${name}.${short_hash(data)}.${ext}'
}

// --- manifest ----------------------------------------------------------------

struct MEntry {
	name         string
	content_type string
	cache        string
}

fn manifest_entry(name string) MEntry {
	return MEntry{
		name:         name
		content_type: content_type_of(name)
		cache:        cache_policy(name)
	}
}

fn build_manifest(entries []MEntry, route_names []string) string {
	mut s := '{\n  "spa_fallback": "index.html",\n  "preload": ["index.html"],\n  "routes": ['
	for i, rn in route_names {
		if i > 0 {
			s += ', '
		}
		s += '"/${rn}"'
	}
	s += '],\n  "entries": [\n'
	for i, e in entries {
		s += '    {"name": "${e.name}", "content_type": "${e.content_type}", "cache": "${e.cache}"}'
		s += if i < entries.len - 1 { ',\n' } else { '\n' }
	}
	s += '  ]\n}\n'
	return s
}

// content_type_of mirrors what static_assets derives from the filename.
fn content_type_of(name string) string {
	return match true {
		name.ends_with('.html') { 'text/html; charset=utf-8' }
		name.ends_with('.css') { 'text/css; charset=utf-8' }
		name.ends_with('.js') { 'text/javascript; charset=utf-8' }
		name.ends_with('.wasm') { 'application/wasm' }
		name.ends_with('.json') { 'application/json' }
		else { 'application/octet-stream' }
	}
}

// cache_policy: the HTML entrypoint and the manifest are no-cache (so a deploy
// that swaps them takes effect immediately); content-hashed assets are immutable.
fn cache_policy(name string) string {
	if name == 'index.html' || name == 'manifest.json' {
		return 'no-cache'
	}
	if is_hashed(name) {
		return 'public, max-age=31536000, immutable'
	}
	return 'public, max-age=3600'
}

// is_hashed reports whether a filename carries a content-hash segment (a run of
// >=6 hex chars between dots), e.g. core.9f3a1c.wasm.
fn is_hashed(name string) bool {
	for part in name.split('.') {
		if part.len >= 6 && all_hex(part) {
			return true
		}
	}
	return false
}

// --- app spec loading --------------------------------------------------------

fn load_app(dir string) !AppSpec {
	folder := os.file_name(os.abs_path(dir))
	path := os.join_path(dir, 'app.json')
	if !os.exists(path) {
		return AppSpec{
			name: folder
		}
	}
	txt := os.read_file(path)!
	root := json2.decode[json2.Any](txt) or { return error('${path}: ${err.msg()}') }.as_map()
	mut routes := []Route{}
	if rs := root['routes'] {
		for r in rs.as_array() {
			m := r.as_map()
			routes << Route{
				path:      (m['path'] or { json2.Any('') }).str()
				component: (m['component'] or { json2.Any('') }).str()
				lazy:      (m['lazy'] or { json2.Any(false) }).bool()
			}
		}
	}
	mut styles := map[string]string{}
	if st := root['styles'] {
		for k, v in st.as_map() {
			styles[k] = v.str()
		}
	}
	return AppSpec{
		name:   (root['name'] or { json2.Any(folder) }).str()
		routes: routes
		styles: styles
	}
}

// reachable_components is the set of component symbols that ship: those named by
// a route. A component named by no route (e.g. UnreachableWidget) is dead and
// dropped — the build never references it, so has_symbol() returns false.
fn reachable_components(routes []Route) []string {
	mut out := []string{}
	for r in routes {
		if r.component != '' && r.component !in out {
			out << r.component
		}
	}
	return out
}

fn lazy_names(routes []Route) []string {
	mut out := []string{}
	for r in routes {
		if r.lazy {
			out << last_seg(r.path)
		}
	}
	return out
}

// --- wasm import-module extraction -------------------------------------------

// wasm_import_modules parses the import section and returns the distinct module
// namespaces the module imports from (e.g. ['env']). Used by Asset.imports_module
// to prove the browser target imports no 'wasi_snapshot_preview1'.
fn wasm_import_modules(b []u8) []string {
	mut mods := []string{}
	if b.len < 8 || b[0] != 0x00 || b[1] != 0x61 || b[2] != 0x73 || b[3] != 0x6d {
		return mods
	}
	mut i := 8
	for i < b.len {
		id := b[i]
		i++
		size, ni := uleb(b, i) or { return mods }
		i = ni
		end := i + int(size)
		if id == 2 { // import section
			mut p := i
			count, np := uleb(b, p) or { return mods }
			p = np
			for _ in 0 .. int(count) {
				mlen, pm := uleb(b, p) or { return mods }
				p = pm
				if p + int(mlen) > b.len {
					return mods
				}
				modname := b[p..p + int(mlen)].bytestr()
				p += int(mlen)
				if modname !in mods {
					mods << modname
				}
				flen, pf := uleb(b, p) or { return mods } // skip field name
				p = pf + int(flen)
				p = skip_import_desc(b, p) or { return mods } // skip descriptor
			}
		}
		i = end
	}
	return mods
}

fn skip_import_desc(b []u8, p0 int) !int {
	mut p := p0
	if p >= b.len {
		return error('truncated import desc')
	}
	kind := b[p]
	p++
	match kind {
		0x00 { // func: typeidx
			_, np := uleb(b, p)!
			p = np
		}
		0x01 { // table: reftype + limits
			p++ // reftype
			p = skip_limits(b, p)!
		}
		0x02 { // mem: limits
			p = skip_limits(b, p)!
		}
		0x03 { // global: valtype + mut
			p += 2
		}
		else {
			return error('unknown import kind ${kind}')
		}
	}

	return p
}

fn skip_limits(b []u8, p0 int) !int {
	mut p := p0
	if p >= b.len {
		return error('truncated limits')
	}
	flag := b[p]
	p++
	_, p2 := uleb(b, p)! // min
	p = p2
	if flag & 0x01 != 0 {
		_, p3 := uleb(b, p)! // max
		p = p3
	}
	return p
}

// uleb decodes an unsigned LEB128 at offset `p`, returning (value, next_offset).
fn uleb(b []u8, p0 int) !(u64, int) {
	mut result := u64(0)
	mut shift := u32(0)
	mut p := p0
	for p < b.len {
		byte_ := b[p]
		p++
		result |= u64(byte_ & 0x7f) << shift
		if byte_ & 0x80 == 0 {
			return result, p
		}
		shift += 7
		if shift >= 64 {
			return error('LEB128 overflow')
		}
	}
	return error('truncated LEB128')
}

// --- small helpers -----------------------------------------------------------

fn short_hash(data []u8) string {
	return sha256.sum(data).hex()[..6]
}

fn last_seg(path string) string {
	trimmed := path.trim_right('/')
	seg := trimmed.all_after_last('/')
	return if seg == '' { 'index' } else { seg }
}

fn all_hex(s string) bool {
	if s == '' {
		return false
	}
	for c in s {
		if !((c >= `0` && c <= `9`) || (c >= `a` && c <= `f`) || (c >= `A` && c <= `F`)) {
			return false
		}
	}
	return true
}

fn glob_match(pattern string, name string) bool {
	return match_glob(pattern, 0, name, 0)
}

fn match_glob(p string, pi0 int, s string, si0 int) bool {
	mut pi := pi0
	mut si := si0
	for pi < p.len {
		if p[pi] == `*` {
			for k in si .. s.len + 1 {
				if match_glob(p, pi + 1, s, k) {
					return true
				}
			}
			return false
		}
		if si >= s.len || s[si] != p[pi] {
			return false
		}
		pi++
		si++
	}
	return si == s.len
}
