// The bundle of an app: the files that a server gives to the browser.
//
// build() compiles the components in <app>/src (see toolchain) and writes <app>/dist: the page
// (index.html), the module (core.wasm), the script that runs it (app.js) and the styles of the
// whole page (app.css). All but the page have a hash of what is in them in their names and, in
// a release, a .gz and a .br beside them. vanilla's static_assets serves that as it is.
module bundle

import os
import compress.gzip
import crypto.sha256
import x.json2
import vcsr.toolchain

const page_name = 'index.html'

@[params]
pub struct BuildOpt {
pub:
	release bool // compiled for size and compressed; else in the least time
}

// Bundle is what a build made.
pub struct Bundle {
pub:
	root     string // the component that the page starts with, or '' if the app starts itself
	warnings []string
mut:
	files map[string][]u8 // by name, in the order they were written
}

// names are those of every file, in the order they were written.
pub fn (b &Bundle) names() []string {
	return b.files.keys()
}

// has reports whether there is a file with this name.
pub fn (b &Bundle) has(name string) bool {
	return name in b.files
}

// bytes is what is in a file.
pub fn (b &Bundle) bytes(name string) ![]u8 {
	return b.files[name] or { return error('there is no ${name} in the bundle') }
}

// text is what is in a file, as a string.
pub fn (b &Bundle) text(name string) !string {
	return b.bytes(name)!.bytestr()
}

// find is the name of the first file that matches, as `core.*.wasm` does.
pub fn (b &Bundle) find(pattern string) !string {
	return b.names().filter(it.match_glob(pattern))[0] or {
		return error('there is no ${pattern} in the bundle')
	}
}

// build compiles the app in the folder `dir` and writes its bundle, in <dir>/dist.
pub fn build(dir string, opt BuildOpt) !Bundle {
	src := os.join_path(dir, 'src')
	if toolchain.components_in(src).len == 0 {
		if toolchain.components_in(dir).len > 0 {
			return error('${dir} is where the components are: build the folder of the app, the one around it')
		}
		return error('there is nothing to build in ${dir}: components go in ${src}, a name.v and a name.html each')
	}
	return pack(dir, toolchain.compile_wasm(src, release: opt.release)!, opt)!
}

// pack writes the bundle of the app in the folder `dir`, compiled already: `made`.
pub fn pack(dir string, made toolchain.Module, opt BuildOpt) !Bundle {
	app := toolchain.app(dir)!
	mut files := map[string][]u8{}
	core_name := hashed('core', 'wasm', made.wasm)
	files[core_name] = made.wasm
	mut tags := [
		'<link rel="preload" href="/${core_name}" as="fetch" type="application/wasm" crossorigin>',
	]

	// the styles of a component are in the module, which adds them
	css := os.read_bytes(os.join_path(dir, 'src', 'styles.css')) or { [] }
	if css.len > 0 {
		name := hashed('app', 'css', css)
		files[name] = css
		tags << '<link rel="stylesheet" href="/${name}">'
	}

	// the browser side of the module, and the call that starts it
	js := (toolchain.host_js.to_string() +
		"\nboot(new URL('${core_name}', import.meta.url));\n").bytes()
	js_name := hashed('app', 'js', js)
	files[js_name] = js
	tags << '<script type="module" src="/${js_name}"></script>'

	html := page(dir, app.name, tags, made.root != '')!.bytes()
	mut entries := [entry(page_name, html)]
	for name, data in files {
		entries << entry(name, data)
	}

	// Nothing was written so far, so an error leaves dist/ as it was. Now a file is written if
	// it changed, the page once all that it loads is there, and only then does what an earlier
	// build left go: a server may be reading, and tests build the same app at the same time.
	out := os.join_path(dir, 'dist')
	os.mkdir_all(out)!
	for name, data in files {
		write(out, name, data)!
	}
	mut warnings := []string{}
	if opt.release {
		for name, data in compress(out, files, mut warnings)! {
			files[name] = data
		}
	}
	files['manifest.json'] = json2.encode(Manifest{
		spa_fallback: page_name
		routes:       app.routes
		entries:      entries
	}, prettify: true).bytes()
	files[page_name] = html
	write(out, 'manifest.json', files['manifest.json'])!
	write(out, page_name, html)!
	prune(out, files)
	return Bundle{
		root:     made.root
		warnings: warnings
		files:    files
	}
}

// write puts a file in the folder `out`, unless it is there already with the same in it. It
// comes whole: whoever is reading has the old one or the new one.
fn write(out string, name string, data []u8) ! {
	path := os.join_path(out, name)
	if (os.read_bytes(path) or { [] }) == data && data.len > 0 {
		return
	}
	part := '${path}.${os.getpid()}.part'
	os.write_file_array(part, data)!
	os.mv(part, path)!
}

// compress writes a .gz and a .br beside each of `files`, which are in `out`, and returns
// them. V has no brotli: that of node is used, if there is one. The name of a file says what is
// in it, so a .br that is there already is of the same content.
fn compress(out string, files map[string][]u8, mut warnings []string) !map[string][]u8 {
	mut made := map[string][]u8{}
	for name, data in files {
		made[name + '.gz'] = gzip.compress(data)!
		write(out, name + '.gz', made[name + '.gz'])!
	}
	paths := files.keys().map(os.join_path(out, it))
	missing := paths.filter(!os.exists(it + '.br'))
	if missing.len > 0 {
		mut args := ['node', '-e', brotli_js]
		args << missing
		res := os.exec(args)
		if res.exit_code != 0 {
			warnings << 'only .gz files, no .br, which take node to write: ${res.output.trim_space()}'
			return made
		}
	}
	for name, _ in files {
		made[name + '.br'] = os.read_bytes(os.join_path(out, name + '.br'))!
	}
	return made
}

const brotli_js = "const { brotliCompressSync } = require('node:zlib');
const { readFileSync, writeFileSync, renameSync } = require('node:fs');
for (const path of process.argv.slice(1)) {
  const part = `\${path}.br.\${process.pid}.part`;
  writeFileSync(part, brotliCompressSync(readFileSync(path)));
  renameSync(part, path + '.br');
}"

// prune takes away what an earlier build left: files with the names this one gives, and
// another hash. Nothing else that is in dist/ is vcsr's to remove.
fn prune(out string, keep map[string][]u8) {
	for f in os.ls(out) or { return } {
		parts := f.split('.')
		if f !in keep && parts.len > 2 && parts[0] in ['core', 'app'] && parts[1].len == 6
			&& parts[1].bytes().all(it.is_hex_digit()) {
			os.rm(os.join_path(out, f)) or {}
		}
	}
}

// hashed is the name of a file with a hash of what is in it: core.9f3a1c.wasm.
fn hashed(name string, ext string, data []u8) string {
	return '${name}.${sha256.sum(data).hex()[..6]}.${ext}'
}
