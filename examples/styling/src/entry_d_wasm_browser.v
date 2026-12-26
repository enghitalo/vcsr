// This page starts with two components side by side, so the app starts it itself. vcsr writes
// the entry of an app whose page starts with one component, and leaves one that exports a
// `boot` alone.
module main

import vcsr.runtime

// V wants a main in a program. The page runs boot() instead.
fn main() {}

@[export: 'boot']
fn boot() {
	mut panel := &Panel{}
	runtime.mount_view(panel.view(), '#app')
	mut badge := &Badge{}
	runtime.mount_view(badge.view(), '#app')
}
