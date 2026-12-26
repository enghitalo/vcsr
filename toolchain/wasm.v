module toolchain

import os

// defines are those that V compiles for the browser with: the backend of the runtime that
// leaves the page to the host, and what of Linux V would put in otherwise.
const defines = ['wasm_browser', 'no_backtrace', 'no_getpid', 'no_gettid', 'no_segfault_handler']

// home is the folder of the vcsr that this program was built from.
const home = os.dir(os.dir(@FILE))

// v_to_c compiles the program in the folder `src` to C, in the folder `out`. It returns the
// file and the options that go with it: those of V, with which an int that gets too big wraps
// around, and what each `#flag` says, as the C files of an app. And what V said of the program:
// its warnings, which are errors in a release. Modules come from the folder `modules` first.
fn v_to_c(src string, out string, modules string, release bool) !([]string, string) {
	// -arch wasm32: 32-bit int and pointers, and no x86 assembly (math.bits)
	mut args := ['-arch', 'wasm32', '-enable-globals', '-cc', 'clang', '-gc', 'none', '-path',
		'${modules}|@vlib|@vmodules']
	for d in defines {
		args << ['-d', d]
	}
	if release {
		// `$if prod` is true, `assert` is left out, and the optimizing is up to clang
		args << ['-prod', '-no-prod-options']
	}
	// as a project: else V compiles the C files that it lists, and for the system it runs on
	list := os.join_path(out, 'options')
	// V would add what the user has in these, which is for the C of this system
	for name in ['CFLAGS', 'LDFLAGS'] {
		os.unsetenv(name)
	}
	args << ['-generate-c-project', out, '-dump-c-flags', list, src]
	said := v(...args)!.split_into_lines().filter(!it.starts_with('Generated C project in '))
	mut c := os.ls(out)!.filter(it.ends_with('.c')).map(os.join_path(out, it))
	vlib := os.join_path(@VEXEROOT, 'vlib')
	for line in os.read_lines(list)! {
		// what V has in C for processes and threads is not for a page
		if line.starts_with('${vlib}/os/') || line.starts_with('${vlib}/sync/') {
			continue
		}
		// an option on each line, and the path that it takes after it, in quotes
		option, path := line.split_once(' "') or { line, '' }
		c << option
		if path != '' {
			c << path#[..-1]
		}
	}
	return c, said.join('\n')
}

// check is an error if the program, in the C that V wrote, does what a module cannot, and what
// would only fail when it gets there:
// - it makes a closure with machine code that V puts together as it runs. V 0.5.3 does so on
//   every system; after it, V has a way for wasm32.
// - it reads the file of an `$embed_file`, whose bytes V only puts in a program with -prod.
fn check(c []string) ! {
	mut name := ''
	for line in c {
		if line.ends_with(') {') && line[0] != `\t` {
			name = line.all_before('(').all_after_last(' ')
		} else if line.contains('closure__closure_create_with_data(') && line[0] == `\t` {
			return error('${name.replace('__', '.')} makes a closure that captures (`fn [x] () { … }`, or a method as a value), and ${@VEXE} cannot do that for the browser: a V after 0.5.3 can')
		} else if line.contains('embed_file__EmbedFileData){') && line.contains('.uncompressed = V_NULL') {
			return error('there is an `$embed_file`, and V only puts the file in the module in a release: build it with --release')
		}
	}
}

// c_to_wasm compiles what V wrote to a module, with the clang of a wasi-sdk. The page can call
// the functions `exports` of it, and what none of them uses is left out.
fn c_to_wasm(c []string, wasm string, exports []string, release bool) ! {
	sdk := os.getenv_opt('WASI_SDK') or { '/opt/wasi-sdk' }
	clang := os.join_path(sdk, 'bin', 'clang')
	sysroot := os.join_path(sdk, 'share', 'wasi-sysroot')
	if !os.exists(clang) || !os.is_dir(sysroot) {
		return error('there is no wasi-sdk at ${sdk}: get one from https://github.com/WebAssembly/wasi-sdk/releases, and say where it is in WASI_SDK')
	}
	runtime := os.join_path(home, 'runtime')
	mut args := [clang, '--sysroot=${sysroot}', '--target=wasm32-wasip1', '-mexec-model=reactor']
	// the C that V writes includes vcsr_host.h, and POSIX headers that WASI does not have
	args << ['-I', runtime, '-I', os.join_path(runtime, 'wasi_compat')]
	for lib in ['mman', 'signal', 'process-clocks'] {
		args << ['-D_WASI_EMULATED_${lib.to_upper().replace('-', '_')}', '-lwasi-emulated-${lib}']
	}
	args << ['-Wl,--no-entry', '-Wl,--export-table', '-Wl,--export=_vinit']
	for name in exports {
		// V leaves out one that is `if debug ?`, or in a file that is not for the browser. The
		// page needs a `boot`.
		args << if name == 'boot' { '-Wl,--export=boot' } else { '-Wl,--export-if-defined=${name}' }
	}
	// The stack is below everything else, where running out of it is an error, and not data
	// that changes (see runtime/wasi_compat/README.md for its size).
	args << ['-Wl,--stack-first', '-Wl,-z,stack-size=${1024 * 1024 + 64 * 1024}']
	args << if release { ['-Oz', '-Wl,--strip-all'] } else { ['-O0', '-Wl,--strip-debug'] }
	args << ['-o', wasm]
	args << c
	run('clang', args)!
}

// v runs the V that vcsr was built with, and returns what it says. V v3 tries a failed build
// again with its old 0.5.2 compiler, which would only hide the error (#35): that is off, and its
// message is an error if it shows up anyway.
pub fn v(args ...string) !string {
	os.setenv('V_MACOS_V3_NO_FALLBACK', '1', true)
	mut all := [@VEXE]
	all << args
	return run('V', all)!
}

// run runs a compiler. What it says is the error if it fails.
fn run(what string, args []string) !string {
	res := os.exec(args)
	if res.exit_code != 0 || res.output.contains('retrying with `') {
		return error('${what} failed:\n${res.output.trim_space()}')
	}
	return res.output
}
