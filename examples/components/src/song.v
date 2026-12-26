// Song — a row of the playlist. It shows the track it is given, and passes on to the page
// what the user did with it.
module main

import vcsr { Emitter, EmitterOf, Prop }

@[vcsr.Component]
struct Song {
	track   Prop[Track]
	rated   EmitterOf[int]
	renamed EmitterOf[string]
	removed Emitter
}
