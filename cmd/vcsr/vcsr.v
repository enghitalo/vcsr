// vcsr — the command-line front door to the compiler, which lives in libraries.
//
//   vcsr build  <app> [--release]  an app of components, or a prebuilt one → <app>/dist
//   vcsr serve  <app> [--port N]   serve that dist/ with the vanilla HTTP server
//   vcsr gen    <src>              only the V of its components: a <name>.gen.v for each
//   vcsr wasm   <src> [--out DIR]  only the module, for a page of your own
//   vcsr update [--rebuild]        git pull + rebuild + reinstall this binary
//   vcsr version | help
module main

import os
import vcsr.bundle
import vcsr.serve
import vcsr.toolchain

const version = '0.0.1'

fn main() {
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

// --- gen: components → <name>.gen.v ------------------------------------------

fn do_gen(rest []string) ! {
	pos, _ := parse_args(rest)
	if pos.len == 0 {
		return error('gen: which components? A folder of them (examples/counter/src), or one (examples/counter/src/counter)')
	}
	comps := if os.is_dir(pos[0]) {
		toolchain.generate(pos[0])!
	} else {
		[toolchain.generate_one(strip_known_ext(pos[0]))!]
	}
	println('✓ generated the V of ${comps.map(it.name).join(', ')} (${pos[0]})')
}

// --- wasm: components → core.wasm + vcsr_host.js -----------------------------

fn do_wasm(rest []string) ! {
	pos, flags := parse_args(rest)
	if pos.len == 0 {
		return error('wasm: which folder of components? For one, examples/counter/src')
	}
	src := pos[0]
	out := flags['out'] or { os.join_path(os.dir(os.abs_path(src)), 'wasm') }
	made := toolchain.compile_wasm(src, release: 'release' in flags)!
	os.mkdir_all(out)!
	wasm := os.join_path(out, 'core.wasm')
	os.write_file_array(wasm, made.wasm)!
	os.write_file(os.join_path(out, 'vcsr_host.js'), toolchain.host_js.to_string())!
	println("✓ ${wasm} (${made.wasm.len} B), and vcsr_host.js to run it: import { boot } from './vcsr_host.js'; boot('./core.wasm')")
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
	toolchain.v('-prod', '-o', tmp, cmddir)!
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

// --- build: app → <app>/dist -------------------------------------------------

fn do_build(rest []string) ! {
	pos, flags := parse_args(rest)
	if pos.len == 0 {
		return error('build: which app? For one, examples/counter')
	}
	app := pos[0].trim_right('/')
	b := bundle.build(app, release: 'release' in flags)!
	dist := os.join_path(app, 'dist')
	println('✓ ${app} → ${dist}' + if b.meta.root != '' {
		', which starts with ${b.meta.root}'
	} else {
		''
	})
	for f in b.names() {
		println('  ${f:-28} ${b.bytes(f)!.len:9} B')
	}
	for w in b.meta.warnings {
		eprintln('warning: ${w}')
	}
	println('  run it:  vcsr serve ${app}')
}

// --- serve: <app>/dist over HTTP ----------------------------------------------

fn do_serve(rest []string) ! {
	pos, flags := parse_args(rest)
	if pos.len == 0 {
		return error('serve: which app? For one, examples/counter')
	}
	port := parse_port(flags['port'] or { '3000' })!
	dist := os.join_path(pos[0], 'dist')
	serve.run(if os.is_dir(dist) { dist } else { pos[0] }, port)!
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
	println('vcsr ${version} — a compiler of components written in V to WebAssembly pages

USAGE:
  vcsr build  <app> [--release]   compile the components in <app>/src → <app>/dist
                                  (--release: small, and compressed)
  vcsr serve  <app> [--port N]    serve <app>/dist (or a dist/) with the vanilla HTTP server
  vcsr gen    <src|component>     only write the V of the components: <name>.gen.v
  vcsr wasm   <src> [--out DIR] [--release]
                                  only core.wasm + vcsr_host.js, for a page of your own
  vcsr update [--rebuild]         git pull + rebuild + reinstall this binary
  vcsr version | help

EXAMPLE:
  vcsr build examples/counter && vcsr serve examples/counter

build and wasm take a wasi-sdk, at /opt/wasi-sdk or where WASI_SDK says.')
}
