// The browser side of this fixture, whose module is written by hand (build/core.wat) for an ABI
// of its own: DOM nodes cross as externref. What vcsr compiles runs on runtime/vcsr_host.js.
const utf8 = new TextDecoder();
let app;

const env = {
  register_template(ptr, len) {
    const t = document.createElement('template');
    t.innerHTML = utf8.decode(new Uint8Array(app.memory.buffer, ptr, len));
    document.body.append(t.content.cloneNode(true));
    return t;
  },
  clone_template: (t) => t.content.cloneNode(true),
};

const { instance } = await WebAssembly.instantiateStreaming(fetch('__CORE_WASM__'), { env });
app = instance.exports;
app.mount(document.body);
document.documentElement.dataset.vcsr = 'mounted';
