// The GENERATED controls.gen.v on the native mock, which must show what Chrome shows
// (../check.mjs).
module main

import os
import vcsr.testdata.steps

fn test_every_step_shows_what_the_browser_shows() {
	mut c := Controls{}
	steps.check(c.view(), os.join_path(@DIR, '..'))!
}
