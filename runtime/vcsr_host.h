#ifndef VCSR_HOST_H
#define VCSR_HOST_H
// Host (JS) imports the wasm rendering backend calls — the vcsr DOM ABI. DOM nodes
// cross as integer HANDLES (an index into a host-side table); strings as (ptr,len)
// into shared linear memory. V emits no prototype for `C.` functions, so this
// header supplies them with import_module/import_name attributes (clean
// `(import "env" "...")`, no --allow-undefined). Pair with -I <repo>/runtime.
#define VCSR_IMPORT(name) __attribute__((import_module("env"), import_name(#name)))

// element creation / template
// (`wrap` is "svg" or "math" for a skeleton to parse inside that element, else empty)
VCSR_IMPORT(host_register_template) int  host_register_template(const unsigned char* html, int len, const unsigned char* wrap, int wl);
VCSR_IMPORT(host_clone)             int  host_clone(int tpl);
VCSR_IMPORT(host_slot_at)           int  host_slot_at(int root, const int* path, int n);
// anchors: the k-th comment child of an element (an `<!---->` slot anchor), or a
// fresh empty text node inserted just before it
VCSR_IMPORT(host_anchor_at)         int  host_anchor_at(int node, int k);
VCSR_IMPORT(host_anchor_text)       int  host_anchor_text(int node, int k);

// per-node mutations (the reactive patches); host_set_text on an anchor comment
// sets its data
VCSR_IMPORT(host_set_text)    void host_set_text(int node, const unsigned char* ptr, int len);
VCSR_IMPORT(host_set_attr)    void host_set_attr(int node, const unsigned char* np, int nl, const unsigned char* vp, int vl);
VCSR_IMPORT(host_set_value)   void host_set_value(int node, const unsigned char* ptr, int len);
// classList.toggle(name, on): class:name bindings and :class
VCSR_IMPORT(host_toggle_class) void host_toggle_class(int node, const unsigned char* np, int nl, int on);
// a component's scoped stylesheet: a <style> in <head>, added once
VCSR_IMPORT(host_add_style)   void host_add_style(const unsigned char* css, int len);

// events: register a listener (its id and generation, see runtime/bind.v); the
// host calls vcsr_dispatch / vcsr_dispatch_input back with them
VCSR_IMPORT(host_on)       void host_on(int node, const unsigned char* ev, int el, int id, int gen);
VCSR_IMPORT(host_on_input) void host_on_input(int node, int id, int gen);

// rows: insert (or move) a node right before an anchor, in the anchor's parent;
// take a node out of its parent
VCSR_IMPORT(host_insert_before) void host_insert_before(int node, int anchor);
VCSR_IMPORT(host_remove)        void host_remove(int node);
// give node handles back to the host (one, or `n` ints at `nodes`)
VCSR_IMPORT(host_free)     void host_free(int node);
VCSR_IMPORT(host_free_all) void host_free_all(const int* nodes, int n);

// mount the cloned root into document.querySelector(sel)
VCSR_IMPORT(host_mount) void host_mount(int root, const unsigned char* sel, int len);
// called once, before any other import: the module's callback entry points as
// function pointers (indirect-function-table indices) — vcsr_dispatch(id, gen),
// vcsr_input_ptr(int) -> int, vcsr_dispatch_input(id, gen, ptr, len)
VCSR_IMPORT(host_init) void host_init(void* dispatch, void* input_ptr, void* dispatch_input);

#endif
