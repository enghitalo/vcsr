// Recipes — two of the routes show it: `/`, and `/for/:meal`, which gives it the meal. What
// is typed is in the address as well, so a link to it, or the way back, brings it up again.
module main

import vcsr { Prop }
import vcsr.router

@[vcsr.Component]
struct Recipes {
	meal Prop[string]
}

fn (r &Recipes) title() string {
	meal := r.meal.get()
	return if meal == '' { 'All recipes' } else { 'For ${meal}' }
}

fn (r &Recipes) text() string {
	return router.query('q')
}

fn (r &Recipes) found() []Dish {
	meal := r.meal.get()
	text := r.text().to_lower()
	return dishes.filter((meal == '' || it.meal == meal) && it.name.to_lower().contains(text))
}

// find writes the address of this page again, with the text. It takes the place of the one
// there is, as the way back is to the page before, and not to every letter.
fn (r &Recipes) find(text string) {
	router.visit('?q=${router.encode(text)}', replace: true)
}

// open visits the first one that is found.
fn (r &Recipes) open() {
	found := r.found()
	if found.len > 0 {
		router.visit('/recipes/${found[0].id}')
	}
}
