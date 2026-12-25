// The browser side of page.v, in runtime/vcsr_host.js: the address, the history, and the
// clicks on links.
module router

#include "vcsr_host.h"

fn C.host_address(buf &u8, cap int) int
fn C.host_visit(url &u8, len int, replace int)
fn C.host_back()
fn C.host_follow_links(has_page voidptr, moved voidptr)

fn host_address() string {
	mut buf := []u8{len: 256}
	n := C.host_address(buf.data, buf.len)
	if n > buf.len {
		buf = []u8{len: n}
		C.host_address(buf.data, n)
	}
	return buf[..n].bytestr()
}

fn host_visit(url string, replace bool) {
	C.host_visit(url.str, url.len, if replace { 1 } else { 0 })
}

fn host_back() {
	C.host_back()
}

fn host_follow_links() {
	C.host_follow_links(voidptr(vcsr_has_page), voidptr(moved))
}

fn vcsr_has_page(path &u8, len int) int {
	return if has_page(unsafe { path.vstring_with_len(len) }) { 1 } else { 0 }
}
