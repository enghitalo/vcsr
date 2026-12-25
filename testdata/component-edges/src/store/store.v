// A module of the app's own: the types of some props are here.
module store

pub struct Track {
pub:
	id    int
	title string
	tags  []string
}

pub enum Size {
	small
	large
}
