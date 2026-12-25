// What the pages show, and what they share: the recipes, and which of them have a star.
module main

import vcsr { signal }

struct Dish {
	id      string // in its address: /recipes/fried-rice
	name    string
	meal    string
	minutes int
	color   string
	needs   []Need // for one
	steps   []string
}

struct Need {
	name   string
	amount int
	unit   string
}

// kept is the recipes with a star, by their id. It is one signal, which the pages and the
// header have as a field: what one of them writes, the others show.
const kept = signal([]string{})

const dishes = [
	Dish{'pancakes', 'Pancakes', 'breakfast', 20, '#e5a13f', [
		Need{'flour', 60, 'g'},
		Need{'milk', 100, 'ml'},
		Need{'eggs', 1, ''},
		Need{'butter', 10, 'g'},
	], [
		'Whisk the flour, the milk and the eggs, and let it rest.',
		'Melt some butter in a hot pan, and pour in a ladle of batter.',
		'Turn it when the top is dry, and give it one more minute.',
	]},
	Dish{'baked-oats', 'Baked oats', 'breakfast', 30, '#b97a48', [
		Need{'oats', 50, 'g'},
		Need{'milk', 120, 'ml'},
		Need{'apples', 1, ''},
		Need{'honey', 10, 'g'},
	], [
		'Grate the apples, and mix them with the oats, the milk and the honey.',
		'Bake it at 180 °C for 25 minutes.',
	]},
	Dish{'tomato-soup', 'Tomato soup', 'lunch', 35, '#d5482c', [
		Need{'tomatoes', 250, 'g'},
		Need{'stock', 150, 'ml'},
		Need{'garlic cloves', 1, ''},
		Need{'cream', 20, 'ml'},
	], [
		'Roast the tomatoes and the garlic until they are soft.',
		'Blend them with the hot stock.',
		'Stir in the cream.',
	]},
	Dish{'lentil-salad', 'Lentil salad', 'lunch', 25, '#8a9444', [
		Need{'lentils', 70, 'g'},
		Need{'carrots', 1, ''},
		Need{'feta', 30, 'g'},
		Need{'olive oil', 10, 'ml'},
	], [
		'Boil the lentils for 20 minutes, and let them cool.',
		'Slice the carrots as thin as you can.',
		'Toss it all with the oil, and crumble the feta on top.',
	]},
	Dish{'fried-rice', 'Fried rice', 'dinner', 15, '#dcb64a', [
		Need{'cooked rice', 180, 'g'},
		Need{'eggs', 1, ''},
		Need{'peas', 40, 'g'},
		Need{'soy sauce', 10, 'ml'},
	], [
		'Scramble the eggs in a hot pan, and set them aside.',
		'Fry the rice and the peas until the rice is crisp.',
		'Add the soy sauce and the eggs.',
	]},
	Dish{'lemon-pasta', 'Lemon pasta', 'dinner', 20, '#eccb5f', [
		Need{'pasta', 100, 'g'},
		Need{'lemons', 1, ''},
		Need{'parmesan', 25, 'g'},
		Need{'butter', 15, 'g'},
	], [
		'Boil the pasta, and keep a cup of its water.',
		'Melt the butter with the zest and the juice of the lemons.',
		'Toss the pasta in it, with the parmesan and some of the water.',
	]},
]
