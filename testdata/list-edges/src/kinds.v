// Types the logic file does not declare: vcsr reads only lists.v, so V finds these.
module main

import vcsr { Signal, signal }

enum Size {
	small
	big
}

type Names = []string

type Cell = int | string

struct Note {
	text &Signal[string]
}

fn note(s string) Note {
	return Note{signal(s)}
}
