// record.mjs — runs a module that vcsr compiled, with no browser, and prints what it asks of
// the page, a line for each call.
//
//   node tests/record.mjs <core.wasm> <vcsr_host.h> [click] [input:Ana] …
//
// The header has what a module can ask for, and what each function takes: that is how the texts
// and the lists of a call are found in the memory of the module. What the page would make (a
// skeleton, a node) is a number here, the next one. Each word after the header is an event, on
// what waits for one with that name.
import { readFileSync } from 'node:fs';

const [wasm, header, ...events] = process.argv.slice(2);
const module = new WebAssembly.Module(readFileSync(wasm));

const memory = () => exports.memory.buffer;
const text = (at, length) => new TextDecoder().decode(new Uint8Array(memory(), at, length));
const send = (value) => {   // to where the module says, for it to read
  const bytes = new TextEncoder().encode(value), at = call(callbacks[1], bytes.length);
  new Uint8Array(memory()).set(bytes, at);
  return [at, bytes.length];
};
const call = (fn, ...args) => exports.__indirect_function_table.get(fn)(...args);

let made = 0, callbacks, typed = [];   // typed: the node and the text of the `input` that runs
const listeners = {};   // the id and the generation of the last one of each event
const env = {};
const declared = /^VCSR_IMPORT\((\w+)\)\s+(int|void)\s+\1\((.*)\);$/gm;
for (const [, name, gives, takes] of readFileSync(header, 'utf8').matchAll(declared)) {
  const types = takes.split(', ').map((param) => param.slice(0, param.lastIndexOf(' ')));
  env[name] = (...args) => {
    const said = [];
    for (let i = 0; i < args.length; i++) {
      if (types[i] === 'const unsigned char*') said.push(JSON.stringify(text(args[i], args[++i])));
      else if (types[i] === 'const int*') said.push(`[${new Int32Array(memory(), args[i], args[++i])}]`);
      else said.push(types[i] === 'void*' ? 'fn' : args[i]);
    }
    console.log(`${name}(${said.join(', ')})`);
    if (name === 'host_init') callbacks = args;
    if (name === 'host_on') listeners[text(args[1], args[2])] = args.slice(-2);
    if (name === 'host_on_input') { listeners.input = args.slice(-2); listeners.field = args[0]; }
    if (name === 'host_typed') return args[0] === typed[0] ? send(typed[1])[1] : -1;
    return gives === 'int' ? ++made : undefined;
  };
}

// a system with nothing in it, but what the module says before it stops
const NOTHING = 52, NO_FOLDER = 8;
const system = {
  environ_sizes_get: (count, size) => { new Uint32Array(memory())[count / 4] = new Uint32Array(memory())[size / 4] = 0; return 0; },
  fd_prestat_get: () => NO_FOLDER,
  fd_write: (_, vectors) => { console.error(text(...new Uint32Array(memory(), vectors, 2))); return NOTHING; },
};
const { exports } = new WebAssembly.Instance(module, {
  env, wasi_snapshot_preview1: new Proxy({}, { get: (_, name) => system[name] ?? (() => NOTHING) }),
});

console.log('imports from', [...new Set(WebAssembly.Module.imports(module).map((i) => i.module))].sort().join(', '));
console.log('exports', WebAssembly.Module.exports(module).map((e) => e.name).sort().join(', '));
exports._initialize();
exports._vinit(0, 0);
console.log('--- boot');
exports.boot();
for (const event of events) {
  console.log(`--- ${event}`);
  const [dispatch, , dispatchInput] = callbacks;
  const [name, value] = event.split(':');
  if (value === undefined) {
    call(dispatch, ...listeners[name]);
  } else {
    typed = [listeners.field, value];
    call(dispatchInput, ...listeners.input, ...send(value));
    typed = [];
  }
}
