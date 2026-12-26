module main

import vcsr

// Pic is a part of a picture whose element HTML knows nothing of.
@[vcsr.Component]
struct Pic {
	size vcsr.Prop[int]
}
