module toolchain

import os

// defines are those that V compiles for the browser with: the backend of the runtime that
// leaves the page to the host, and what of Linux V would put in otherwise.
const defines = ['wasm_browser', 'no_backtrace', 'no_getpid', 'no_gettid', 'no_segfault_handler']

// home is the folder of the vcsr that this program was built from.
const home = os.dir(os.dir(@FILE))

// v_to_c compiles the program in the folder `src` to C. Modules come from the folder
// `modules` first.
fn v_to_c(src string, c_file string, modules string) ! {
	// -arch wasm32: 32-bit int and pointers, and no x86 assembly (math.bits)
	mut args := ['-arch', 'wasm32', '-enable-globals', '-cc', 'clang', '-gc', 'none', '-path',
		'${modules}|@vlib|@vmodules']
	for d in defines {
		args << ['-d', d]
	}
	args << ['-o', c_file, src]
	v(...args)!
}

// no_closures is an error if the program, in the C that V wrote, makes a closure with machine
// code that V puts together as it runs: a module cannot do that, and would only fail when it
// gets there. V 0.5.3 does so on every system; after it, V has a way for wasm32.
fn no_closures(c []string) ! {
	mut name := ''
	for line in c {
		if line.ends_with(') {') && line[0] != `\t` {
			name = line.all_before('(').all_after_last(' ')
		} else if line.contains('closure__closure_create_with_data(') && line[0] == `\t` {
			return error('${name.replace('__', '.')} makes a closure that captures (`fn [x] () { … }`, or a method as a value), and ${@VEXE} cannot do that for the browser: a V after 0.5.3 can')
		}
	}
}

// said are the formats that runtime/say.c knows, as V writes them in its C.
const said = ['"%d"', '"%p"', '"%p\\n"', '"%s"', '"%.*s\\n"']

// say has runtime/say.c print what V says on stderr, in the C that V wrote. A call with any
// other format, which only the app itself or a module of it makes, keeps the printf of the
// libc, and then the module has that one too.
fn say(c string) string {
	mut text := c
	mut others := text.count('v3_eprintf(') - 1 // and the macro itself
	for format in said {
		text = text.replace('fprintf(stderr, ${format}, ', 'vcsr_say(${format}, ')
		others -= text.count('v3_eprintf(${format}, ')
	}
	if others > 0 {
		return text
	}
	return text.replace('fprintf(v3_eprint_begin(), __VA_ARGS__)', '(v3_eprint_begin(), vcsr_say(__VA_ARGS__))')
}

// wasi_sdk is the folder of the wasi-sdk, which has the C compiler and the libc for a module.
pub fn wasi_sdk() !string {
	sdk := os.getenv_opt('WASI_SDK') or { '/opt/wasi-sdk' }
	if !os.exists(os.join_path(sdk, 'bin', 'clang'))
		|| !os.is_dir(os.join_path(sdk, 'share', 'wasi-sysroot')) {
		return error('there is no wasi-sdk at ${sdk}: get one from https://github.com/WebAssembly/wasi-sdk/releases, and say where it is in WASI_SDK')
	}
	return sdk
}

// c_to_wasm compiles what V wrote to a module, with the clang of the wasi-sdk `sdk`. The page
// can call the functions `exports` of it, and what none of them uses is left out.
fn c_to_wasm(sdk string, c_file string, wasm string, exports []string, release bool) ! {
	runtime := os.join_path(home, 'runtime')
	mut args := [os.join_path(sdk, 'bin', 'clang'),
		'--sysroot=${os.join_path(sdk, 'share', 'wasi-sysroot')}', '--target=wasm32-wasip1',
		'-mexec-model=reactor']
	args << '-w' // the C is that of V: its warnings only hide an error
	// the C that V writes includes vcsr_host.h, and POSIX headers that WASI does not have
	args << ['-I', runtime, '-I', os.join_path(runtime, 'wasi_compat')]
	for lib in ['mman', 'signal', 'process-clocks'] {
		args << ['-D_WASI_EMULATED_${lib.to_upper().replace('-', '_')}', '-lwasi-emulated-${lib}']
	}
	args << ['-Wl,--no-entry', '-Wl,--export-table', '-Wl,--export=_vinit']
	for name in exports {
		// V leaves out one that is `if debug ?`, or in a file that is not for the browser
		args << '-Wl,--export-if-defined=${name}'
	}
	// The stack is below everything else, where running out of it is an error, and not data
	// that changes (see runtime/wasi_compat/README.md for its size).
	args << ['-Wl,--stack-first', '-Wl,-z,stack-size=${1024 * 1024 + 64 * 1024}']
	args << if release { ['-Oz', '-flto', '-Wl,--strip-all'] } else { ['-O0', '-Wl,--strip-debug'] }
	args << ['-o', wasm, c_file, os.join_path(runtime, 'say.c')]
	run('clang', args)!
}

// v runs the V that vcsr was built with. V v3 tries a failed build again with its old 0.5.2
// compiler, which would only hide the error (#35): that is off, and its message is an error
// if it shows up anyway.
pub fn v(args ...string) ! {
	os.setenv('V_MACOS_V3_NO_FALLBACK', '1', true)
	mut all := [@VEXE]
	all << args
	run('V', all)!
}

// run runs a compiler, whose output is the error if it fails.
fn run(what string, args []string) ! {
	res := os.exec(args)
	if res.exit_code != 0 || res.output.contains('retrying with `') {
		return error('${what} failed:\n${res.output.trim_space()}')
	}
}
