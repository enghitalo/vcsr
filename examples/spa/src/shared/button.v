// Shared design-system component — LOGIC only (template: button.html, styles:
// button.css). Used by more than one route, so the build hoists it into
// core.wasm: one copy, its <template> registered once, cloned by every route.
// Illustrative source.
module shared

import vcsr { Emitter }

@[vcsr.Component]
pub struct Button {
pub:
	label string
	click Emitter
}
