// Playlist — LOGIC only; the template is playlist.html and its styles playlist.css.
// The page: it has the tracks, gives each Song its own, and hears what the user did there.
module main

import vcsr { Signal, signal }

struct Track {
	id     int
	artist string
mut:
	title string
	stars int
}

@[vcsr.Component]
struct Playlist {
mut:
	tracks &Signal[[]Track] = signal([
		Track{1, 'The Lanterns', 'Slow harbor', 3},
		Track{2, 'Ana Vale', 'Paper boats', 5},
		Track{3, 'Motor Club', 'Night bus', 2},
		Track{4, 'Ana Vale', 'Harbor lights', 4},
	])
	query  &Signal[string] = signal('')
}

fn (mut p Playlist) found() []Track {
	query := p.query.get().to_lower()
	return p.tracks.get().filter(it.title.to_lower().contains(query))
}

// average is the stars the tracks have on average, rounded.
fn (mut p Playlist) average() int {
	tracks := p.tracks.get()
	mut sum := 0
	for t in tracks {
		sum += t.stars
	}
	return if tracks.len == 0 { 0 } else { (sum + tracks.len / 2) / tracks.len }
}

fn (mut p Playlist) rate(id int, stars int) {
	mut tracks := p.tracks.get().clone()
	for mut t in tracks {
		if t.id == id {
			t.stars = stars
		}
	}
	p.tracks.set(tracks)
}

fn (mut p Playlist) rename(id int, title string) {
	mut tracks := p.tracks.get().clone()
	for mut t in tracks {
		if t.id == id {
			t.title = title
		}
	}
	p.tracks.set(tracks)
}

fn (mut p Playlist) remove(id int) {
	p.tracks.set(p.tracks.get().filter(it.id != id))
}

fn (mut p Playlist) sort() {
	p.tracks.set(p.tracks.get().sorted(a.stars > b.stars))
}
