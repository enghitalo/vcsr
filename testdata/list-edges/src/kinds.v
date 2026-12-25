// Types the logic file does not declare: vcsr reads only lists.v, so V finds these.
module main

import vcsr { Signal, signal }

enum Size {
	small
	big
}

type Names = []string

type Cell = int | string

// Row is only here, and nothing uses it: when the runtime had a type of that name, V took
// this one for it in `tag in post.tags`, which showed something else than the tags
struct Row {
	id int
}

struct Note {
	text &Signal[string]
}

fn note(s string) Note {
	return Note{signal(s)}
}
