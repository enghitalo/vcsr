// Types the logic file does not declare: vcsr reads only lists.v, so V finds these.
module main

import vcsr { Signal, signal }

enum Size {
	small
	big
}

type Names = []string

type Cell = int | string

// Row, Key and ListRow are names that the runtime had for types of its own: V 0.5.3 took one
// for the other then, so the page showed something else, or did not compile. For Row it was
// enough that the app has one.
struct Row {
	id int
}

struct Key {
	id int
}

struct ListRow {
	id int
}

struct Note {
	text &Signal[string]
}

fn note(s string) Note {
	return Note{signal(s)}
}
