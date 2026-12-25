// Dishes — a list of recipes, each a link to its page.
module main

import vcsr { Prop }

@[vcsr.Component]
struct Dishes {
	dishes Prop[[]Dish]
}
