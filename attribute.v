module vcsr

// Component marks the struct that holds a component's logic, in its `name.v`:
//
//	@[vcsr.Component]
//	struct Counter { … }
//
// vcsr finds the struct by it and generates its view() and style(). V only checks
// the mark: it refuses an attribute no schema declares, and this is the schema.
@[attribute: 'struct']
pub struct Component {}
