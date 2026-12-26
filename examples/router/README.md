# Example: router

A cookbook of several pages: a list, a page for each recipe, the ones with a star, and one
for an address that has nothing to show.

![Six recipes as cards, each with a plate, under links to all of them, those for breakfast, lunch and dinner, and the two that are saved. The link to all is marked, and there is a field to find a recipe](screenshot.png)

## Run it

```sh
vcsr build examples/router
vcsr serve examples/router     # open http://localhost:3000
```

Pick **Dinner**, type `rice` and press Enter, give the recipe a star and go on to the next.
The address says where you are, so any of it can be a link, and the buttons of the browser
lead back and forth. Nothing is loaded on the way.
`make screenshots` re-runs [check.mjs](check.mjs) in Chrome and refreshes the image above.

## Which page an address shows

[app.json](app.json), beside `src/`, has the routes: a path, and the component that is its
page.

```json
{
  "routes": [
    { "path": "/", "component": "Recipes" },
    { "path": "/for/:meal", "component": "Recipes" },
    { "path": "/recipes/:id", "component": "Recipe" },
    { "path": "/saved", "component": "Saved" },
    { "path": "/*", "component": "NotFound" }
  ]
}
```

vcsr makes a component of them, `Routes`, which shows the page of the address. What is
around the pages puts it where they go. From [src/app.html](src/app.html):

```html
<main><Routes /></main>
```

- A part of a path is a text, a parameter (`:id`), for whatever the address has there, or a
  `*` at the end, for all that is left.
- The first route that takes the address has it. One that would never have its turn, like
  `/recipes/new` after `/recipes/:id`, is an error of the build, and so is a component that
  is not there.
- One more `/` at the end of an address changes nothing.
- An app that puts `<Routes />` nowhere is its pages, with nothing around them. It can also
  put it where it is only at times, as in an `@if` for those who have logged in: the address
  is another meanwhile, and its page is there when the place is.
- An app with `/*` has a page for every address of its site: a link to a file there needs a
  `download`, or a `target`.

## What a page gets

A parameter is a prop of the page, a `Prop[string]` with its name. From
[src/recipe.v](src/recipe.v):

```v
@[vcsr.Component]
struct Recipe {
	id     Prop[string]
	people &Signal[int]      = signal(2)
	kept   &Signal[[]string] = kept
}
```

From one recipe to the next the page stays, and `id` is another: what shows it follows, and
the rest is as the user left it, like for how many people it is. The same `id` with another
query is nothing new to what shows it. On the way to another route the page goes, with the
signals it has.

What has to last is a constant, and the components that need it have it as a field, like
`kept` here: `const kept = signal([]string{})`, in [src/cookbook.v](src/cookbook.v). What the
page of a recipe writes there, the header and the page of the saved ones show.

## Links, and the address in V

A link is an `<a href="…">`. The app follows a plain click on one that leads to a page of its
own, or to the one it is on with another query. The rest is for the browser, as always: Ctrl
and a click, a `target`, a `download`, another site, and an address that none of the routes
takes.

`import vcsr.router` is for the V of a component:

| | |
|---|---|
| `router.path()` | the path of the address, as text: `/recipes/fried-rice`, `/pão` |
| `router.query('q')` | what the address says of `q` after its `?`, or `''` |
| `router.visit('/saved')` | leads there, as a link does |
| `router.visit('?q=rice', replace: true)` | the same page with another query, in place of the address there is: the way back does not go by it |
| `router.back()` | the button of the browser |
| `router.encode(text)` | a text as an address can have it: `'?q=${router.encode(text)}'` |

`path()` and `query()` are followed, like a signal, and each on its own. So the links at the
top know which one is of this page, and the list of recipes keeps no state:
[src/recipes.v](src/recipes.v) reads the text from the address, and what is typed writes it
there. An app with no routes can do that too: its one page is the one of the address it was
opened at.

`visit()` never runs a script (`javascript:…`), so it can take what an address says, as in
`router.visit(router.query('next'))`. That can lead to another site, though.

The browser takes some 200 addresses in ten seconds, and leaves the rest. The app goes on: it
shows the last one, and tells the browser when it takes one again.

A page starts at its top, or at the `id` that its address names (`/saved#rice`), when it is
the window that scrolls. The way back leads to where it was left. So does loading it again, if
it is as long as it was from the start: an image needs a `width` and a `height` for that.

An address that is opened, or loaded again, has to get the page from the server, though it is
no file: `vcsr serve` does that, and so does vanilla's `static_assets`. Both take one with a dot
at its end, like `/recipes/v1.2`, for a file that is not there. `router.encode()` writes the
dot in another way that the browser reads as one, so a link to
`'/recipes/${router.encode(name)}'` can be opened whatever the name is.

## Not there yet

- All the pages are in one module: `"lazy": true` in a route does nothing.
- The title is that of `index.html` on every page.
- The app has to be at the root of its site.

## Files

- [app.json](app.json), the routes
- six triplets: `app`, what is around the pages, `recipes`, `recipe`, `saved` and `notfound`,
  the pages, and `dishes`, the list in two of them
- [src/cookbook.v](src/cookbook.v), the recipes and what the pages share
- [index.html](index.html), the page around it all, with the styles of the whole page
- the native test [src/app_test.v](src/app_test.v) (`make test`), a visit on the mock DOM
- the browser check [check.mjs](check.mjs) (`make examples`)
