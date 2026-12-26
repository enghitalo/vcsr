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
// a boolean attribute: there or not
VCSR_IMPORT(host_set_flag)    void host_set_flag(int node, const unsigned char* np, int nl, int on);
// what a form field holds (see bind_value_ctx): a text, and another one that says the same
// (the name of an enum's value, if its text is something else), or an empty one. `how` is
// bits: 1 a @bind gives it, 2 it is a number, 4 the user is typing it, 8 it is what the
// binding gave last (see give_value)
VCSR_IMPORT(host_set_value)   void host_set_value(int node, const unsigned char* ptr, int len, const unsigned char* np, int nl, int how);
// the text in a field while handlers run for what the user types in it, written where
// vcsr_input_ptr says, returning the length; -1 for any other node or time
VCSR_IMPORT(host_typed)       int  host_typed(int node);
// classList.toggle(name, on): class:name bindings and :class
VCSR_IMPORT(host_toggle_class) void host_toggle_class(int node, const unsigned char* np, int nl, int on);
// a component's scoped stylesheet: a <style> in <head>, added once
VCSR_IMPORT(host_add_style)   void host_add_style(const unsigned char* css, int len);

// events: register a listener (its id and generation, see runtime/bind.v); the
// host calls vcsr_dispatch / vcsr_dispatch_input back with them. `mods` are the event's
// modifiers with a space between them, `keys` the keys it is for, one per line
VCSR_IMPORT(host_on)       void host_on(int node, const unsigned char* ev, int el, const unsigned char* mods, int ml, const unsigned char* keys, int kl, int id, int gen);
VCSR_IMPORT(host_on_input) void host_on_input(int node, int id, int gen);
// the event whose handler is running: its name (0), the value of the field it fired on
// (1) or its key (2), written where vcsr_input_ptr says, returning the length; and as
// bits, whether that field is on (1) and the keys held (2 ctrl, 4 shift, 8 alt, 16 meta)
VCSR_IMPORT(host_event_text)  int host_event_text(int what);
VCSR_IMPORT(host_event_flags) int host_event_flags(void);

// rows: insert (or move) a node right before an anchor, in the anchor's parent;
// take a node out of its parent
VCSR_IMPORT(host_insert_before) void host_insert_before(int node, int anchor);
VCSR_IMPORT(host_remove)        void host_remove(int node);
// give node handles back to the host (one, or `n` ints at `nodes`)
VCSR_IMPORT(host_free)     void host_free(int node);
VCSR_IMPORT(host_free_all) void host_free_all(const int* nodes, int n);

// the address, for an app with routes (see router/page.v): its path and its query, written
// to `buf` if they fit in `cap` bytes, returning the length; go to another one (in place of
// the one there is, with `replace`), or back; and from now on ask `has_page(ptr, len)` about
// the path of each link that is clicked, and tell `moved()` when the address is another
VCSR_IMPORT(host_address)      int  host_address(unsigned char* buf, int cap);
VCSR_IMPORT(host_visit)        void host_visit(const unsigned char* url, int len, int replace);
VCSR_IMPORT(host_back)         void host_back(void);
VCSR_IMPORT(host_follow_links) void host_follow_links(void* has_page, void* moved);

// mount the cloned root into document.querySelector(sel)
VCSR_IMPORT(host_mount) void host_mount(int root, const unsigned char* sel, int len);
// called once, before any other import: the module's callback entry points as
// function pointers (indirect-function-table indices) — vcsr_dispatch(id, gen),
// vcsr_input_ptr(int) -> int, vcsr_dispatch_input(id, gen, ptr, len)
VCSR_IMPORT(host_init) void host_init(void* dispatch, void* input_ptr, void* dispatch_input);

// not of the host: what V says on stderr (see say.c)
void vcsr_say(const char* format, ...);

#endif
