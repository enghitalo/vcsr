module main

import vcsr { EmitterOf, Prop }

// Keeper saves when it is clicked and when it leaves. Nothing shows its number, so nothing
// follows it in between.
@[vcsr.Component]
struct Keeper {
	id    Prop[int]
	saved EmitterOf[int]
}

fn (mut k Keeper) save() {
	k.saved.emit(k.id.get())
}

fn (mut k Keeper) on_destroy() {
	k.save()
}
