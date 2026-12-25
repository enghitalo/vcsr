// Phase 07 — the module that the browser runs, with no browser: V compiled to wasm for real,
// and each call that it makes to the page (tests/record.mjs writes them down). `make examples`
// is the same with the page: vcsr_host.js, in Chrome.
module main

import os
import vcsr.toolchain

const repo = os.dir(@DIR)
const header = os.join_path(repo, 'runtime', 'vcsr_host.h')
const app = os.join_path(os.temp_dir(), 'vcsr_phase_07_${os.getpid()}')

fn testsuite_end() {
	os.rmdir_all(app) or {}
}

fn put(file string, text string) {
	path := os.join_path(app, file)
	os.mkdir_all(os.dir(path)) or { panic(err) }
	os.write_file(path, text) or { panic(err) }
}

// What a write touches is all that is patched, and no node is asked for twice.
fn test_a_module_asks_the_page_for_what_changes_and_no_more() {
	toolchain.wasi_sdk() or {
		eprintln('${@FN}: skipped, ${err.msg()}')
		return
	}
	node := os.find_abs_path_of_executable('node') or {
		eprintln('${@FN}: skipped, there is no node')
		return
	}
	put('src/hello.v', "module main

import vcsr { Signal, signal }

@[vcsr.Component]
struct Hello {
	name  &Signal[string] = signal('you')
	count &Signal[int]    = signal(0)
}

fn (h &Hello) more() {
	h.count.set(h.count.get() + 1)
}
")
	put('src/hello.html', '<section>
  <h1>{{ name }}: {{ count }}</h1>
  <p>{{ count * 2 }}</p>
  <input @bind="name">
  <button @click="more">+</button>
</section>
')
	for release in [false, true] {
		made := toolchain.compile_wasm(os.join_path(app, 'src'), release: release)!
		assert made.root == 'Hello'
		core := os.join_path(app, 'core.wasm')
		os.write_file_array(core, made.wasm)!
		res := os.exec([node, os.join_path(@DIR, 'record.mjs'), core, header, 'click', 'input:Ana'])
		assert res.output == 'imports from env, wasi_snapshot_preview1
exports __indirect_function_table, _initialize, _vinit, boot, memory
--- boot
host_init(fn, fn, fn)
host_register_template("<section><h1></h1><p></p><input><button>+</button></section>", "")
host_clone(1)
host_slot_at(2, [0])
host_slot_at(2, [1])
host_slot_at(2, [2])
host_slot_at(2, [3])
host_set_text(3, "you: 0")
host_set_text(4, "0")
host_typed(5)
host_set_value(5, "you", "", 1)
host_on_input(5, 0, 0)
host_on(6, "click", "", "", 1, 0)
host_mount(2, "#app")
--- click
host_set_text(3, "you: 1")
host_set_text(4, "2")
--- input:Ana
host_set_text(3, "Ana: 1")
host_typed(5)
host_set_value(5, "Ana", "", 5)
', 'release: ${release}'
	}
}

// clang holds the V to the header, and nothing holds the JS to it: a function that takes one
// more would only be wrong as it runs.
fn test_the_page_has_every_function_that_a_module_can_ask_for() {
	mut asked := map[string]int{}
	for line in os.read_lines(header)! {
		if line.starts_with('VCSR_IMPORT(') {
			asked[line.find_between('(', ')')] = params(line.all_after(')').find_between('(', ')'))
		}
	}
	mut given := map[string]int{}
	for line in os.read_lines(os.join_path(repo, 'runtime', 'vcsr_host.js'))! {
		if line.starts_with('    host_') {
			given[line.trim_space().all_before('(')] = params(line.find_between('(', ')'))
		}
	}
	assert asked.len > 20
	assert asked == given
}

fn params(list string) int {
	return if list in ['', 'void'] { 0 } else { list.count(',') + 1 }
}
