// vcsr — the command-line front door to the implemented compiler.
//
// The pipeline (phases 01–11) lives in libraries; this binary wires them into
// commands a developer runs:
//
//   vcsr gen    <triplet|dir>     analyze .v/.html/.css triplet(s) → write <name>.gen.v
//   vcsr wasm   <src> [--out DIR] gen + compile a component src dir → core.wasm (v -cc clang)
//   vcsr build  <app> [--release] bundle an app dir → <app>/dist (hashing, br/gz, manifest)
//   vcsr serve  <dist> [--port N] serve a built dist/ with the vanilla HTTP server
//   vcsr update [--rebuild]       git pull + rebuild + reinstall this binary
//   vcsr version | help
//
// `wasm` emits a browser-ABI core.wasm from a V component via Path 2 (v -cc clang
// + wasi-sdk), using the runtime's host-owned-DOM backend (the native mock tree's
// string-keyed maps + closures don't run on wasm — see docs/WASM-PATHS-ANALYSIS.md
// §2.1, examples/counter/wasm). `build` still consumes prebuilt wasm from
// <app>/build/.
module main

import os
import vcsr.bundle
import vcsr.component
import enghitalo.vanilla.core
import enghitalo.vanilla.http1_1.response
import enghitalo.vanilla.server
import enghitalo.vanilla.static_assets

const version = '0.0.1'

// What `vcsr wasm` writes next to core.wasm: the vcsr-owned host ABI (rewritten
// every build) and a default app.js + page (written once, never overwritten).
// (Bound to consts, not passed inline: V rejects `$embed_file(..)` as a call
// argument.)
const vcsr_host_js = $embed_file('../../runtime/vcsr_host.js')
const wasm_app_js = $embed_file('templates/wasm_app.js')
const wasm_index_html = $embed_file('templates/wasm_index.html')

// V v3 retries a failed compile with its old 0.5.2 compiler (the "v1
// fallback"). vcsr's recipes target v3, so that retry would only hide v3's real
// error behind a build from another compiler (#35): turn it off for every V
// this process runs, and treat its message as a failure if it shows up anyway.
const v_no_fallback_env = 'V_MACOS_V3_NO_FALLBACK'
const v_fallback_marker = 'retrying with `'

fn main() {
	os.setenv(v_no_fallback_env, '1', true)
	args := os.args#[1..]
	if args.len == 0 {
		usage()
		exit(1)
	}
	cmd := args[0]
	rest := args#[1..]
	match cmd {
		'gen' {
			do_gen(rest) or { fail(err) }
		}
		'wasm' {
			do_wasm(rest) or { fail(err) }
		}
		'update' {
			do_update(rest) or { fail(err) }
		}
		'build' {
			do_build(rest) or { fail(err) }
		}
		'serve' {
			do_serve(rest) or { fail(err) }
		}
		'version', '--version', '-v' {
			println('vcsr ${version}')
		}
		'help', '--help', '-h' {
			usage()
		}
		else {
			eprintln('vcsr: unknown command "${cmd}"\n')
			usage()
			exit(2)
		}
	}
}

// --- gen: triplet → name.gen.v ----------------------------------------------

fn do_gen(rest []string) ! {
	pos, _ := parse_args(rest)
	if pos.len == 0 {
		return error('gen: missing <triplet> path or dir (e.g. examples/counter/src/counter)')
	}
	if os.is_dir(pos[0]) {
		bases := triplets_in(pos[0])
		if bases.len == 0 {
			return error('gen: no .v + .html triplets in ${pos[0]}')
		}
		gen_triplets(bases)!
		return
	}
	gen_triplets([strip_known_ext(pos[0])])!
}

// triplets_in lists every component triplet (`name.html` with a `name.v` beside
// it) directly inside `dir`, as extension-less base paths.
fn triplets_in(dir string) []string {
	mut out := []string{}
	mut names := os.ls(dir) or { return out }
	names.sort()
	for f in names {
		if f.ends_with('.html') {
			base := os.join_path(dir, f.all_before_last('.html'))
			if os.is_file('${base}.v') {
				out << base
			}
		}
	}
	return out
}

// gen_triplets writes a `<name>.gen.v` for each of the `base.{v,html,css}` triplets, which
// are of one directory. It reads every other one there too: a template can use any of them.
// What is wrong with one that is not asked for is only told if it may be the reason.
fn gen_triplets(bases []string) ! {
	if bases.len == 0 {
		return
	}
	dir := os.dir(bases[0])
	names := bases.map(os.file_name(it))
	all := triplets_in(dir)
	for base in bases {
		if !os.is_file('${base}.v') || !os.is_file('${base}.html') {
			return error('gen: ${base} needs a .v and a .html')
		}
	}
	mut sources := []string{}
	mut beside := map[string]component.Logic{}
	mut others := '' // what is wrong with those that are not asked for
	for base in all {
		sources << os.read_file('${base}.v')!
		logic := component.read_logic(sources.last()) or {
			if os.file_name(base) in names {
				return error('${base}: ${err.msg()}')
			}
			others += '\n${base}: ${err.msg()}'
			continue
		}
		beside[logic.name] = logic
	}
	mut comps := []component.Component{}
	mut made := []component.Generated{}
	for i, base in all {
		html := os.read_file('${base}.html')!
		css := if os.exists('${base}.css') { os.read_file('${base}.css')! } else { '' }
		asked := os.file_name(base) in names
		c := component.analyze(v: sources[i], html: html, css: css, components: beside) or {
			if asked {
				return error('${base}: ${err.msg()}${others}')
			}
			continue
		}
		comps << c
		if asked {
			made << c.codegen() or { return error('${base}: ${err.msg()}${others}') }
		}
	}
	component.check_nesting(comps)!
	for gen in made {
		out := os.join_path(dir, gen.filename)
		os.write_file(out, gen.source)!
		println('✓ generated ${out}  (compiles_with_stock_v=${gen.compiles_with_stock_v})')
	}
}

// --- wasm: component src dir → core.wasm (Path 2; host-owned-DOM backend) ----
//
// Runs the V→C→clang recipe with -d wasm_browser so the runtime compiles its
// map-free, closure-free wasm backend (the native mock tree uses string-keyed
// maps + closures, neither of which run on wasm — see docs/WASM-PATHS-ANALYSIS.md
// §2.1). Needs an unpacked wasi-sdk (set WASI_SDK, default /opt/wasi-sdk).
fn do_wasm(rest []string) ! {
	pos, flags := parse_args(rest)
	if pos.len == 0 {
		return error('wasm: missing <component src> dir (e.g. examples/counter/src)')
	}
	src := pos[0]
	if !os.is_dir(src) {
		return error('wasm: "${src}" is not a directory')
	}
	// regenerate every triplet's view()/style(), so the wasm never builds a stale
	// *.gen.v
	gen_triplets(triplets_in(src))!
	out := flags['out'] or { os.join_path(os.dir(src.trim_right('/')), 'wasm') }
	os.mkdir_all(out)!

	wasi_sdk := if w := os.getenv_opt('WASI_SDK') { w } else { '/opt/wasi-sdk' }
	clang := os.join_path(wasi_sdk, 'bin', 'clang')
	sysroot := os.join_path(wasi_sdk, 'share', 'wasi-sysroot')
	if !os.exists(clang) || !os.is_dir(sysroot) {
		return error('wasm: wasi-sdk not found at ${wasi_sdk} — set WASI_SDK to an unpacked wasi-sdk')
	}
	// repo root holds runtime/vcsr_host.h (the DOM-ABI prototypes the C needs).
	runtime_inc := os.join_path(os.dir(os.dir(os.dir(@FILE))), 'runtime')
	cfile := os.join_path(out, 'core.c')
	wasmfile := os.join_path(out, 'core.wasm')

	// 1) V → C, host-owned-DOM backend (-d wasm_browser); strip Linux-only bits.
	//    -arch wasm32: 32-bit int/pointers, and no x86 inline asm (math.bits).
	run_step('V→C', [@VEXE, '-arch', 'wasm32', '-d', 'wasm_browser', '-d', 'no_backtrace', '-d',
		'no_getpid', '-d', 'no_gettid', '-d', 'no_segfault_handler', '-enable-globals', '-cc',
		'clang', '-gc', 'none', '-o', cfile, src])!

	// 2) C → wasm, reactor model; -I runtime for vcsr_host.h, -I wasi_compat for
	//    the POSIX headers V's preamble includes but WASI lacks. The stack has 1 MiB
	//    (components inside themselves go as deep as the data does) and comes first in
	//    the memory, so one that is too deep stops the page instead of writing over its
	//    data. It has 64 KiB more because V's vmemcpy & co. treat any pointer <= 0xFFFF
	//    as null (see runtime/wasi_compat/README.md); the data comes after it.
	compat_inc := os.join_path(runtime_inc, 'wasi_compat')
	run_step('C→wasm', [clang, '--sysroot=${sysroot}', '--target=wasm32-wasip1',
		'-mexec-model=reactor', '-Wl,--no-entry', '-Wl,--export-all', '-Wl,--export-table',
		'-Wl,--strip-all', '-Wl,--stack-first', '-Wl,-z,stack-size=${1024 * 1024 + 64 * 1024}',
		'-I', compat_inc, '-I', runtime_inc, '-D_WASI_EMULATED_MMAN', '-lwasi-emulated-mman',
		'-D_WASI_EMULATED_SIGNAL', '-lwasi-emulated-signal', '-D_WASI_EMULATED_PROCESS_CLOCKS',
		'-lwasi-emulated-process-clocks', '-O3', '-o', wasmfile, cfile])!

	os.rm(cfile) or {}
	println('✓ ${wasmfile}  (${os.file_size(wasmfile)} B)')

	// the host ABI is vcsr's: rewrite it every build so it always matches the
	// imports this core.wasm was compiled against
	os.write_file(os.join_path(out, 'vcsr_host.js'), vcsr_host_js.to_string())!
	// the page entry + shell are the app's: write defaults once, never clobber
	// (same "default unless the app ships its own" rule as bundle's loader_js)
	app_js := os.join_path(out, 'app.js')
	if !os.exists(app_js) {
		os.write_file(app_js, wasm_app_js.to_string())!
		println('+ ${app_js}  (default entry — edit freely; re-runs keep it)')
	} else if !(os.read_file(app_js) or { '' }).contains('vcsr_host.js') {
		eprintln('warning: ${app_js} does not import ./vcsr_host.js — it carries its own copy of the host ABI, which may not match this core.wasm; delete it to get the default')
	}
	index_html := os.join_path(out, 'index.html')
	if !os.exists(index_html) {
		os.write_file(index_html, wasm_index_html.to_string())!
		println('+ ${index_html}')
	}
	println('  run it:  vcsr serve ${out}  (sets Content-Type: application/wasm)')
}

// run_step runs one external build command (an argument array, no shell),
// surfacing its output on failure. A build V handed to its 0.5.2 fallback is a
// failure too: it is not v3's output (see v_no_fallback_env).
fn run_step(label string, args []string) ! {
	res := os.exec(args)
	if res.exit_code != 0 || res.output.contains(v_fallback_marker) {
		return error('wasm: ${label} step failed:\n${res.output}')
	}
}

// --- update: pull latest from GitHub, rebuild, reinstall the running binary --
//
// vcsr is built from source, so "update" = fast-forward the source repo to
// origin, then `v -prod` rebuild it over the running executable. `--rebuild`
// skips the git step (rebuild+install the current source — handy after local
// edits). The repo path is baked at compile time (@FILE); if it has moved,
// re-clone git@github.com:enghitalo/vcsr.git.
fn do_update(rest []string) ! {
	_, flags := parse_args(rest)
	repo := repo_root()
	exe := os.executable()

	if 'rebuild' !in flags {
		if !os.is_dir(os.join_path(repo, '.git')) {
			return error('update: vcsr source repo not found at ${repo}\n  clone git@github.com:enghitalo/vcsr.git there, or pass --rebuild to rebuild the current source')
		}
		branch := git_out(repo, 'rev-parse', '--abbrev-ref', 'HEAD')
		before := git_out(repo, 'rev-parse', '--short', 'HEAD')
		println('vcsr: fetching origin/${branch} …')
		pull := os.exec(['git', '-C', repo, 'pull', '--ff-only', 'origin', branch])
		if pull.exit_code != 0 {
			return error('update: git pull --ff-only failed:\n${pull.output.trim_space()}\n  reconcile local changes (or push them), or pass --rebuild to just rebuild the current source')
		}
		after := git_out(repo, 'rev-parse', '--short', 'HEAD')
		if before == after {
			println('  already on the latest origin/${branch} (${after}); rebuilding to refresh the binary…')
		} else {
			println('  ${before} → ${after}')
		}
	}

	// build to a temp beside the target, then rename over it — a running binary
	// can't be written in place (ETXTBSY), but rename(2) swaps it atomically.
	tmp := exe + '.new'
	cmddir := os.join_path(repo, 'cmd', 'vcsr')
	println('vcsr: building ${exe} …')
	run_step('build', [@VEXE, '-prod', '-o', tmp, cmddir])!
	os.mv(tmp, exe) or {
		os.rm(tmp) or {}
		return error('update: built ok but failed to install to ${exe}: ${err.msg()}')
	}
	println('✓ vcsr ${version} installed at ${exe}  (${git_out(repo, 'rev-parse', '--short', 'HEAD')})')
}

// repo_root is the vcsr source tree this binary was built from (cmd/vcsr/vcsr.v
// → up three). Baked at compile time via @FILE.
fn repo_root() string {
	return os.dir(os.dir(os.dir(@FILE)))
}

// git_out runs `git -C repo <args>` and returns trimmed stdout (or '?' on error).
fn git_out(repo string, args ...string) string {
	mut argv := ['git', '-C', repo]
	argv << args
	r := os.exec(argv)
	return if r.exit_code == 0 { r.output.trim_space() } else { '?' }
}

// --- build: app dir → app/dist ----------------------------------------------

fn do_build(rest []string) ! {
	pos, flags := parse_args(rest)
	if pos.len == 0 {
		return error('build: missing <app> directory (e.g. testdata/dashboard-app)')
	}
	app := pos[0]
	// A bundle-ready app ships an app.json + prebuilt browser-ABI wasm in build/.
	// The examples/ apps are vcsr-dialect authoring source (no app.json, no
	// prebuilt wasm — V can't emit browser wasm yet), so point the user at `gen`.
	if !os.exists(os.join_path(app, 'app.json')) {
		return error('build: "${app}" is not a bundle-ready app — no app.json.
  `build` bundles an app dir with app.json + prebuilt build/*.wasm (e.g. testdata/dashboard-app).
  The examples/ apps are vcsr-dialect source; generate a component instead:  vcsr gen <triplet>')
	}
	if !os.exists(os.join_path(app, 'build', 'core.wasm')) {
		return error('build: "${app}/build/core.wasm" not found — no prebuilt browser-ABI wasm to bundle.
  V cannot emit browser wasm yet, so an app must ship its compiled core.wasm in build/ (see docs/WASM-PATHS-ANALYSIS.md).')
	}
	b := bundle.build(app, release: 'release' in flags)!
	dist := os.join_path(app, 'dist')
	println('✓ built ${app} → ${dist}/')
	println('  wasm_opt=${b.meta.wasm_opt_level}  stripped=${b.meta.names_stripped}  prefetch=${b.meta.prefetch_routes}')
	mut files := os.ls(dist) or { []string{} }
	files.sort()
	mut total := i64(0)
	mut n := 0
	for f in files {
		p := os.join_path(dist, f)
		if !os.is_file(p) {
			continue // skip any nested dirs — only count emitted assets
		}
		sz := os.file_size(p)
		total += i64(sz)
		n++
		println('  ${f:-34} ${sz:9} B')
	}
	println('  ${n} files, ${total} B total')
}

// --- serve: dist/ via vanilla -----------------------------------------------

fn do_serve(rest []string) ! {
	pos, flags := parse_args(rest)
	if pos.len == 0 {
		return error('serve: missing <dist> directory (e.g. testdata/dashboard-app/dist)')
	}
	dist := pos[0]
	port := parse_port(flags['port'] or { '3000' })!
	assets := static_assets.new(static_assets.Config{ root: dist })!
	mut backend := server.IOBackend.epoll
	$if darwin {
		backend = server.IOBackend.kqueue
	}
	// `assets` is built once and is read-only thereafter (static_assets.AssetServer
	// only reads its maps in respond_into), so capturing it in the handler and
	// sharing it across the server's workers needs no lock — same as the const+
	// top-level-fn form in examples/serve-with-vanilla.
	mut srv := server.new_server(
		port:            port
		io_multiplexing: backend
		handler:         fn [assets] (req []u8, mut out []u8, _client_fd int, _worker_state voidptr, mut _event_loop core.EventLoop) core.Step {
			assets.respond_into(req, mut out) or {
				out << response.tiny_bad_request_response
				return .close
			}
			return .done
		}
	)!
	println('vcsr: serving ${dist} on http://localhost:${port}  (Ctrl-C to stop)')
	srv.run()
}

// --- helpers ----------------------------------------------------------------

// parse_args splits positionals from flags. `--out X`/`--port N` take a value;
// every other `--flag` is a boolean ('true').
fn parse_args(a []string) ([]string, map[string]string) {
	mut pos := []string{}
	mut flags := map[string]string{}
	mut i := 0
	for i < a.len {
		x := a[i]
		if x.starts_with('--') {
			key := x[2..]
			if key in ['out', 'port'] && i + 1 < a.len && !a[i + 1].starts_with('--') {
				flags[key] = a[i + 1]
				i += 2
				continue
			}
			flags[key] = 'true'
		} else {
			pos << x
		}
		i++
	}
	return pos, flags
}

// parse_port validates a port is 1..65535. V's string.int() silently yields 0
// on a non-numeric value (which would bind an ephemeral port), so guard it.
fn parse_port(s string) !int {
	if s == '' || !s.bytes().all(it >= `0` && it <= `9`) {
		return error('serve: invalid --port "${s}" (expected 1..65535)')
	}
	p := s.int()
	if p < 1 || p > 65535 {
		return error('serve: --port ${p} out of range (1..65535)')
	}
	return p
}

fn strip_known_ext(p string) string {
	for ext in ['.v', '.html', '.css'] {
		if p.ends_with(ext) {
			return p#[..-ext.len]
		}
	}
	return p
}

fn fail(err IError) {
	eprintln('vcsr: ${err.msg()}')
	exit(1)
}

fn usage() {
	println('vcsr ${version} — CSR→WASM compiler for V (phases 01–11 implemented)

USAGE:
  vcsr gen    <triplet|dir>       generate <name>.gen.v for a .v/.html/.css triplet (or each in a dir)
  vcsr wasm   <src> [--out DIR]   gen + compile a component src dir → core.wasm + vcsr_host.js
  vcsr build  <app> [--release]   bundle an app dir → <app>/dist (hashing, br/gz, manifest)
  vcsr serve  <dist> [--port N]   serve a built dist/ with the vanilla HTTP server
  vcsr update [--rebuild]         git pull + rebuild + reinstall this binary
  vcsr version | help

EXAMPLES:
  vcsr gen    examples/counter/src/counter
  vcsr wasm   examples/counter/src              # → examples/counter/wasm/core.wasm
  vcsr build  testdata/dashboard-app --release
  vcsr serve  testdata/dashboard-app/dist --port 3000
  vcsr update                                   # pull latest from GitHub + reinstall

NOTE: `wasm` compiles a V component to a browser-ABI core.wasm via Path 2
(v -cc clang + wasi-sdk; set WASI_SDK), using the runtime host-owned-DOM backend
(see docs/WASM-PATHS-ANALYSIS.md + examples/counter/wasm). `build` still consumes
prebuilt wasm from <app>/build/. `gen` and `wasm` run fully today.')
}
