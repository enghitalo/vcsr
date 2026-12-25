// The native program: prints the page as the mock DOM renders it.
module main

fn main() {
	mut page := &Page{}
	println(page.view().html())
}
