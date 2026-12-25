module vcsr

// DomEvent is what a handler can know of the DOM event that runs it. A template calls
// it `$event`, and passes the whole of it or a part:
//
//	<input @keydown="pressed($event)">
//	<input @input="name.set($event.value)">
//
// It is not called Event, a name that an app may give to a type of its own.
pub struct DomEvent {
pub:
	name    string // `click`, `keydown`, …
	value   string // what the form field it fired on holds
	checked bool   // whether that is a checkbox or a radio button that is on
	key     string // the key of a keyboard event: `a`, `Enter`, `ArrowUp`, …
	ctrl    bool   // the keys held during a mouse or keyboard event
	shift   bool
	alt     bool
	meta    bool
}
