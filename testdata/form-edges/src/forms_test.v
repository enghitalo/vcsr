// The GENERATED forms.gen.v on the native mock, which must show what Chrome shows
// (../check.mjs).
module main

import os
import vcsr.testdata.steps

fn test_every_step_shows_what_the_browser_shows() {
	mut f := Forms{}
	steps.check(f.view(), os.join_path(@DIR, '..'))!
}
