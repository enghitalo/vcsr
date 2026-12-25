// Phase 17 — the rows of a @for (vcsr.runtime, list.v).
//
// The list is an effect: when its source changes it matches the items with the rows
// on the page, by :key, so the rows that stay keep their elements. These pin that
// against the native mock DOM, with the fns codegen emits written by hand.
//
//   v -enable-globals test tests/phase_17_runtime_list_test.v
module main

import vcsr { signal }
import vcsr.runtime { ForRow, SlotDesc, Template, View, bind_event_ctx, bind_if_ctx, bind_list_ctx, bind_text_ctx }

// Pets is the component of
//
//   <ul>
//     <li @for="(i, pet) in list" :key="pet.id">{{ i }}:{{ pet.name }} <input><button @click="remove(pet.id)">x</button></li>
//   </ul>
//
// The <input> is not bound: what the user typed is in the element, so it shows which
// element a row has.
struct Pet {
	id   int
	name string
}

@[heap]
struct Pets {
	keyed bool = true
mut:
	list  &vcsr.Signal[[]Pet] = unsafe { nil }
	extra &vcsr.Signal[int]   = signal(0) // read while a row is built, not by its bindings
	reads int   // how many times the list read its source
	built []int // the ids of the rows built, in order
	shown []int // the ids of the rows that asked for their text, in order
}

const pets_tpl = Template{
	html:  '<ul><!----></ul>'
	slots: [SlotDesc{ kind: .list, path: [], anchor: 0 }]
}

const pet_tpl = Template{
	html:  '<li><!----><input><button>x</button></li>'
	slots: [SlotDesc{
		kind:   .text
		path:   []
		anchor: 0
	}, SlotDesc{
		kind: .event
		path: [1]
		name: 'click'
	}]
}

fn pets_read(ctx voidptr, list voidptr) {
	mut p := unsafe { &Pets(ctx) }
	p.reads++
	items := p.list.get()
	if p.keyed {
		for pet in items {
			runtime.add_key(list, pet.id)
		}
	}
	runtime.patch_list[Pet](list, items, pet_view)
}

fn pet_view(ctx voidptr) View {
	mut row := unsafe { &ForRow[Pet](ctx) }
	mut p := unsafe { &Pets(row.ctx) }
	p.built << row.item.peek().id + p.extra.get()
	mut ins := pet_tpl.instance()
	bind_text_ctx(mut ins, 0, ctx, pet_label)
	bind_event_ctx(mut ins, 1, ctx, pet_remove)
	return ins.view()
}

fn pet_label(ctx voidptr) string {
	mut row := unsafe { &ForRow[Pet](ctx) }
	mut p := unsafe { &Pets(row.ctx) }
	pet := row.item.get()
	p.shown << pet.id
	return '${row.index.get()}:${pet.name}'
}

fn pet_remove(ctx voidptr) {
	mut row := unsafe { &ForRow[Pet](ctx) }
	mut p := unsafe { &Pets(row.ctx) }
	id := row.item.get().id
	p.list.set(p.list.get().filter(it.id != id))
}

fn pets_view(p &Pets) View {
	mut ins := pets_tpl.instance()
	bind_list_ctx(mut ins, 0, voidptr(p), pets_read)
	return ins.view()
}

// some are pets named by a letter each: 'abc' is a (id 97), b and c
fn some(names string) []Pet {
	return names.bytes().map(Pet{
		id:   int(it)
		name: it.ascii_str()
	})
}

// texts is the text of each row on the page, in order, with what its input holds
fn texts(dom View) []string {
	mut out := []string{}
	for i in 1 .. dom.count('li') + 1 {
		typed := dom.value_of('li:nth-child(${i}) input')
		out << dom.text('li:nth-child(${i})').trim_string_right('x') + if typed == '' {
			''
		} else {
			'=' + typed
		}
	}
	return out
}

fn test_a_row_per_item_before_the_anchor() {
	mut p := &Pets{
		list: signal([]Pet{})
	}
	dom := pets_view(p)
	assert dom.html() == '<ul><!----></ul>'
	p.list.set(some('ab'))
	assert dom.html() == '<ul><li>0:a<!----><input><button>x</button></li><li>1:b<!----><input><button>x</button></li><!----></ul>'
	p.list.set([]Pet{})
	assert dom.html() == '<ul><!----></ul>'
	assert p.list.subscriber_count() == 1 // the list: a row reads its item from its own signal
}

// a row goes where its item goes, with its elements: nothing is built again, and what
// the user typed stays with the item. Its index follows.
fn test_a_row_follows_its_key() {
	mut p := &Pets{
		list: signal(some('abcd'))
	}
	dom := pets_view(p)
	dom.input('li:nth-child(1) input', 'A')
	dom.input('li:nth-child(3) input', 'C')
	p.list.set(some('dcba'))
	assert texts(dom) == ['0:d', '1:c=C', '2:b', '3:a=A']
	p.list.set(some('cxad')) // b leaves, x comes, c goes first
	assert texts(dom) == ['0:c=C', '1:x', '2:a=A', '3:d']
	p.list.set(some('xad'))
	assert texts(dom) == ['0:x', '1:a=A', '2:d']
	p.list.set(some('cxad')) // c is back: another row
	assert texts(dom) == ['0:c', '1:x', '2:a=A', '3:d']
	assert p.built.map(u8(it).ascii_str()).join('') == 'abcdxc'
	assert p.reads == 5
	p.extra.set(0) // what building a row read is no reason to run the list again
	assert p.reads == 5
}

// the item of a key may change: the row stays, and its bindings follow
fn test_a_kept_row_shows_its_new_item() {
	mut p := &Pets{
		list: signal(some('ab'))
	}
	dom := pets_view(p)
	dom.input('li:nth-child(2) input', 'B')
	p.list.set([Pet{ id: 98, name: 'bob' }, Pet{
		id:   97
		name: 'ada'
	}])
	assert texts(dom) == ['0:bob=B', '1:ada']
	assert p.built.len == 2
}

// a write patches the rows whose item or place is another now, however long the list is
fn test_a_write_patches_only_the_rows_that_changed() {
	mut p := &Pets{
		list: signal(some('abcd'))
	}
	dom := pets_view(p)
	p.shown.clear()
	mut list := p.list.get().clone()
	list[1] = Pet{
		id:   98
		name: 'bob'
	}
	p.list.set(list)
	assert texts(dom) == ['0:a', '1:bob', '2:c', '3:d']
	assert p.shown == [98]
	p.shown.clear()
	p.list.set(some('acbd')) // c and b trade places, and b has its name again
	assert texts(dom) == ['0:a', '1:c', '2:b', '3:d']
	assert 97 !in p.shown && 100 !in p.shown
	p.shown.clear()
	p.list.set(some('acbd'))
	assert p.shown == []
}

// without a :key a row belongs to a place in the list, not to an item
fn test_without_a_key_rows_keep_their_places() {
	mut p := &Pets{
		keyed: false
		list:  signal(some('abc'))
	}
	dom := pets_view(p)
	dom.input('li:nth-child(1) input', 'first')
	p.list.set(some('cb'))
	assert texts(dom) == ['0:c=first', '1:b']
	p.list.set(some('xcba'))
	assert texts(dom) == ['0:x=first', '1:c', '2:b', '3:a']
	assert p.built.len == 5 // the three rows, then the two more the longer list needs
}

// two items with one key are a mistake, but each still has a row
fn test_a_repeated_key_makes_a_row_each() {
	mut p := &Pets{
		list: signal(some('aba'))
	}
	dom := pets_view(p)
	assert texts(dom) == ['0:a', '1:b', '2:a']
	p.list.set(some('baab'))
	assert texts(dom) == ['0:b', '1:a', '2:a', '3:b']
	assert p.built.len == 4
	p.list.set(some('b'))
	assert texts(dom) == ['0:b']
}

// a click in a row acts on the item the row shows now
fn test_an_event_in_a_row_sees_its_item() {
	mut p := &Pets{
		list: signal(some('abc'))
	}
	dom := pets_view(p)
	p.list.set(some('cab'))
	dom.dispatch('li:nth-child(1) button', 'click')
	assert texts(dom) == ['0:a', '1:b']
	dom.dispatch('li:nth-child(2) button', 'click')
	assert texts(dom) == ['0:a']
}

// a row that goes away gives back its effects, listeners and node handles, and so do
// the rows of a view that goes away
fn test_rows_leave_nothing_behind() {
	handles, listeners := runtime.live_handles(), runtime.live_listeners()
	mut p := &Pets{
		list: signal([]Pet{})
	}
	mut dom := pets_view(p)
	empty := runtime.live_handles()
	for _ in 0 .. 3 {
		p.list.set(some('abc'))
		assert runtime.live_handles() == empty + 9 // each row: its root and two slots
		assert runtime.live_listeners() == listeners + 3
		p.list.set(some('c'))
		assert runtime.live_handles() == empty + 3
		p.list.set([]Pet{})
		assert runtime.live_handles() == empty
		assert runtime.live_listeners() == listeners
	}
	p.list.set(some('abc'))
	dom.dispose()
	assert runtime.live_handles() == handles && runtime.live_listeners() == listeners
	assert p.list.subscriber_count() == 0
	p.list.set(some('ab')) // nobody is there to see it
	assert runtime.live_handles() == handles
}

// Dice gives the same random numbers on every run.
struct Dice {
mut:
	seed u32
}

fn (mut d Dice) roll(n int) int {
	d.seed = d.seed * 1664525 + 1013904223
	return int((d.seed >> 8) % u32(n))
}

// Any list may follow any other. 400 random ones: rows in order, one built only for a
// key that was not there, and what was typed in the others still there.
fn test_random_lists() {
	mut dice := Dice{20261225}
	handles := runtime.live_handles()
	mut p := &Pets{
		list: signal([]Pet{})
	}
	mut dom := pets_view(p)
	mut typed := map[int]string{} // by the id of a row on the page
	for round in 0 .. 400 {
		mut items := p.list.peek().clone()
		match dice.roll(6) {
			0 {
				items = []Pet{}
				for id in 0 .. 26 {
					if dice.roll(3) == 0 {
						items << some((u8(`a`) + u8(id)).ascii_str())
					}
				}
			}
			1 {
				items.reverse_in_place()
			}
			2 {
				if items.len > 0 {
					pet := items[dice.roll(items.len)]
					items = items.filter(it.id != pet.id)
					items.insert(dice.roll(items.len + 1), pet)
				}
			}
			3 {
				if items.len > 0 {
					items.delete(dice.roll(items.len))
				}
			}
			4 {
				for i := items.len - 1; i > 0; i-- {
					j := dice.roll(i + 1)
					items[i], items[j] = items[j], items[i]
				}
			}
			else {
				id := dice.roll(26)
				if items.all(it.id != id + `a`) {
					items.insert(dice.roll(items.len + 1), some((u8(`a`) + u8(id)).ascii_str()))
				}
			}
		}
		were := p.list.peek().map(it.id)
		p.built.clear()
		p.list.set(items)
		assert p.built.sorted() == items.map(it.id).filter(it !in were).sorted()
		for id in were {
			if items.all(it.id != id) {
				typed.delete(id)
			}
		}
		mut want := []string{}
		for i, pet in items {
			want << '${i}:${pet.name}' + if pet.id in typed { '=' + typed[pet.id] } else { '' }
		}
		assert texts(dom) == want
		if items.len > 0 {
			at := dice.roll(items.len)
			typed[items[at].id] = 'r${round}'
			dom.input('li:nth-child(${at + 1}) input', 'r${round}')
		}
	}
	dom.dispose()
	assert runtime.live_handles() == handles
}

// The same with keys that repeat: a key keeps as many rows as it had, or as it has now.
fn test_random_lists_with_repeated_keys() {
	mut dice := Dice{7}
	mut p := &Pets{
		list: signal([]Pet{})
	}
	dom := pets_view(p)
	mut were := []int{len: 40} // how many rows each key has
	for _ in 0 .. 100 {
		mut items := []Pet{}
		mut now := []int{len: 40}
		for _ in 0 .. dice.roll(80) {
			k := dice.roll(40)
			now[k]++
			items << Pet{
				id:   k * 7919
				name: '${k}'
			}
		}
		p.built.clear()
		p.list.set(items)
		mut want := []string{}
		for i, pet in items {
			want << '${i}:${pet.name}'
		}
		assert texts(dom) == want
		for k in 0 .. 40 {
			built := p.built.filter(it == k * 7919).len
			assert built == if now[k] > were[k] { now[k] - were[k] } else { 0 }
		}
		were = now.clone()
	}
}

// --- what a :key can be -----------------------------------------------------------

@[heap]
struct Keys[T] {
mut:
	list  &vcsr.Signal[[]T] = unsafe { nil }
	built int
}

const key_tpl = Template{
	html:  '<li><input></li>'
	slots: []
}

fn keys_read[T](ctx voidptr, list voidptr) {
	mut k := unsafe { &Keys[T](ctx) }
	items := k.list.get()
	for item in items {
		runtime.add_key(list, item)
	}
	runtime.patch_list[T](list, items, key_view[T])
}

fn key_view[T](ctx voidptr) View {
	mut row := unsafe { &ForRow[T](ctx) }
	mut k := unsafe { &Keys[T](row.ctx) }
	k.built++
	mut ins := key_tpl.instance()
	return ins.view()
}

// keyed renders `items`, numbers the rows by typing in them, then reverses the list:
// it returns the numbers in the order the rows are in then
fn keyed[T](items []T) string {
	mut k := &Keys[T]{
		list: signal[[]T](items)
	}
	mut tpl := pets_tpl.instance()
	bind_list_ctx(mut tpl, 0, voidptr(k), keys_read[T])
	dom := tpl.view()
	for i in 1 .. items.len + 1 {
		dom.input('li:nth-child(${i}) input', '${i}')
	}
	k.list.set(items.reverse())
	assert k.built == items.len
	mut out := ''
	for i in 1 .. items.len + 1 {
		out += dom.value_of('li:nth-child(${i}) input')
	}
	return out
}

enum Size {
	small
	big
	huge
}

fn test_keys_of_every_kind() {
	assert keyed([1, -1, 0, 7]) == '4321'
	assert keyed([u64(1) << 63, 1, u64(1) << 32]) == '321'
	assert keyed([i8(-1), 1, 127]) == '321'
	assert keyed(['', 'a', 'b', 'ab', 'ba']) == '54321'
	assert keyed([1.5, -1.5, 0.25]) == '321'
	assert keyed([true, false]) == '21'
	assert keyed([`a`, `é`, `b`]) == '321'
	assert keyed([Size.huge, .small, .big]) == '321'
}

// --- rows in rows -----------------------------------------------------------------

// Board is
//
//   <ul>
//     <li @for="col in cols" :key="col.name">
//       <b @if="col.cards.len > 0">{{ title }} {{ col.cards[0] }}</b>
//       <i @for="card in col.cards" :key="card">{{ col.name }}{{ card }}</i>
//     </li>
//   </ul>
struct Col {
	name string
mut:
	cards []string
}

@[heap]
struct Board {
mut:
	title &vcsr.Signal[string] = unsafe { nil }
	cols  &vcsr.Signal[[]Col]  = unsafe { nil }
}

const col_tpl = Template{
	html:  '<li><!----><!----></li>'
	slots: [SlotDesc{
		kind:   .cond
		path:   []
		anchor: 0
	}, SlotDesc{
		kind:   .list
		path:   []
		anchor: 1
	}]
}

const first_tpl = Template{
	html:  '<b></b>'
	slots: [SlotDesc{ kind: .text, path: [] }]
}

const card_tpl = Template{
	html:  '<i></i>'
	slots: [SlotDesc{ kind: .text, path: [] }]
}

fn cols_read(ctx voidptr, list voidptr) {
	mut b := unsafe { &Board(ctx) }
	items := b.cols.get()
	for col in items {
		runtime.add_key(list, col.name)
	}
	runtime.patch_list[Col](list, items, col_view)
}

fn col_view(ctx voidptr) View {
	mut ins := col_tpl.instance()
	bind_if_ctx(mut ins, 0, ctx, col_has_cards, first_view)
	bind_list_ctx(mut ins, 1, ctx, cards_read)
	return ins.view()
}

fn col_has_cards(ctx voidptr) int {
	mut row := unsafe { &ForRow[Col](ctx) }
	return if row.item.get().cards.len > 0 { 0 } else { -1 }
}

fn first_view(ctx voidptr, _ int) View {
	mut ins := first_tpl.instance()
	bind_text_ctx(mut ins, 0, ctx, first_card)
	return ins.view()
}

fn first_card(ctx voidptr) string {
	mut row := unsafe { &ForRow[Col](ctx) }
	mut b := unsafe { &Board(row.ctx) }
	return b.title.get() + ' ' + row.item.get().cards[0]
}

fn cards_read(ctx voidptr, list voidptr) {
	mut row := unsafe { &ForRow[Col](ctx) }
	items := row.item.get().cards
	for card in items {
		runtime.add_key(list, card)
	}
	runtime.patch_list[string](list, items, card_view)
}

fn card_view(ctx voidptr) View {
	mut ins := card_tpl.instance()
	bind_text_ctx(mut ins, 0, ctx, card_text)
	return ins.view()
}

fn card_text(ctx voidptr) string {
	mut row := unsafe { &ForRow[string](ctx) }
	mut outer := unsafe { &ForRow[Col](row.ctx) }
	return outer.item.get().name + row.item.get()
}

fn board_view(b &Board) View {
	mut ins := pets_tpl.instance()
	bind_list_ctx(mut ins, 0, voidptr(b), cols_read)
	return ins.view()
}

// a row holds other blocks, and reads the row around it. The rows inside follow their
// own list; an @if in the row acts before what it guards (`cards[0]`).
fn test_lists_and_conditions_inside_a_row() {
	handles := runtime.live_handles()
	mut b := &Board{
		title: signal('first')
		cols:  signal([Col{'x', ['1', '2']}, Col{'y', []}])
	}
	mut dom := board_view(b)
	clean := fn (dom View) string {
		return dom.html().replace('<!---->', '')
	}
	assert clean(dom) == '<ul><li><b>first 1</b><i>x1</i><i>x2</i></li><li></li></ul>'
	b.title.set('top')
	assert clean(dom) == '<ul><li><b>top 1</b><i>x1</i><i>x2</i></li><li></li></ul>'
	b.cols.set([Col{'y', ['3']}, Col{'x', []}]) // each changes sides
	assert clean(dom) == '<ul><li><b>top 3</b><i>y3</i></li><li></li></ul>'
	b.cols.set([Col{'x', ['2', '1']}])
	assert clean(dom) == '<ul><li><b>top 2</b><i>x2</i><i>x1</i></li></ul>'
	dom.dispose()
	assert b.title.subscriber_count() == 0 && b.cols.subscriber_count() == 0
	assert runtime.live_handles() == handles
}

// the item a row has shares what is behind it with the one in the list, so a change made
// in place leaves them alike: it is shown all the same
fn test_an_item_that_changed_in_place_is_shown() {
	mut b := &Board{
		title: signal('first')
		cols:  signal([Col{'x', ['1', '2']}])
	}
	dom := board_view(b)
	mut cols := b.cols.get().clone()
	cols[0].cards[0] = '9'
	b.cols.set(cols)
	assert dom.text('b') == 'first 9'
	assert dom.text('i') == 'x9'
}

// Shows is a list whose rows show their item as V writes it
@[heap]
struct Shows[T] {
mut:
	list  &vcsr.Signal[[]T] = unsafe { nil }
	times int // how many times the rows were asked for their text
}

fn shows_read[T](ctx voidptr, list voidptr) {
	mut s := unsafe { &Shows[T](ctx) }
	runtime.patch_list[T](list, s.list.get(), shows_view[T])
}

fn shows_view[T](ctx voidptr) View {
	mut ins := first_tpl.instance()
	bind_text_ctx(mut ins, 0, ctx, shows_text[T])
	return ins.view()
}

fn shows_text[T](ctx voidptr) string {
	mut row := unsafe { &ForRow[T](ctx) }
	mut s := unsafe { &Shows[T](row.ctx) }
	s.times++
	return '${row.item.get()}'
}

// tells_apart gives a row each of `items` in turn, twice: the first time it shows the
// new item, the second there is nothing to do. It returns how often that was not so.
fn tells_apart[T](items []T) int {
	mut s := &Shows[T]{
		list: signal[[]T]([items.last()])
	}
	mut ins := pets_tpl.instance()
	bind_list_ctx(mut ins, 0, voidptr(s), shows_read[T])
	dom := ins.view()
	for item in items {
		s.list.set([item])
		s.list.set([item])
		assert dom.text('b') == '${item}'
	}
	return s.times - 1 - items.len
}

struct Plain {
	name string
	id   int
	big  i64
	cost f64
	done bool
	size Size
}

// a row follows a change of any value of its item, and only a change where the item
// holds plain values and nothing else
fn test_every_value_of_an_item_counts() {
	p := Plain{'a', 1, 2, 3.5, false, .small}
	assert tells_apart([p, Plain{ ...p, name: 'b' }, p, Plain{ ...p, id: 2 }, p, Plain{ ...p, big: 3 },
		p, Plain{ ...p, cost: 3.25 }, p, Plain{ ...p, done: true }, p, Plain{ ...p, size: .big }]) == 0
	assert tells_apart(['a', 'b', '']) == 0
	assert tells_apart([1, 2, 0]) == 0
	assert tells_apart([1.5, 1.25, 0]) == 0
	assert tells_apart([true, false]) == 0
	assert tells_apart([Size.big, .huge, .small]) == 0
	assert tells_apart([[1], [2], [1, 2]]) == 3
	assert tells_apart([{
		'a': 1
	}, {
		'a': 2
	}]) == 2
}

// --- a handler that runs while a row leaves ------------------------------------------
//
// Taking the row that has the focus off the page blurs it there and then, so handlers
// above it run in the middle of the list's work (see phase 14 for @if).

// Crew is
//
//   <section @focusout="left">
//     <div @if="open">
//       <p @for="id in ids" :key="id"><input>{{ names[id] }}</p>
//     </div>
//   </section>
@[heap]
struct Crew {
mut:
	open  &vcsr.Signal[bool]     = unsafe { nil }
	ids   &vcsr.Signal[[]int]    = unsafe { nil }
	names &vcsr.Signal[[]string] = unsafe { nil }
	built []int
	left  fn (mut c Crew) = unsafe { nil }
	view  View
}

const crew_tpl = Template{
	html:  '<section><!----></section>'
	slots: [SlotDesc{
		kind: .event
		path: []
		name: 'focusout'
	}, SlotDesc{
		kind:   .cond
		path:   []
		anchor: 0
	}]
}

const crew_list_tpl = Template{
	html:  '<div><!----></div>'
	slots: [SlotDesc{ kind: .list, path: [], anchor: 0 }]
}

const member_tpl = Template{
	html:  '<p><input><!----></p>'
	slots: [SlotDesc{ kind: .text, path: [], anchor: 0 }]
}

fn crew_left(ctx voidptr) {
	mut c := unsafe { &Crew(ctx) }
	c.left(mut c)
}

fn crew_open(ctx voidptr) int {
	mut c := unsafe { &Crew(ctx) }
	return if c.open.get() { 0 } else { -1 }
}

fn crew_list(ctx voidptr, _ int) View {
	mut ins := crew_list_tpl.instance()
	bind_list_ctx(mut ins, 0, ctx, crew_read)
	return ins.view()
}

fn crew_read(ctx voidptr, list voidptr) {
	mut c := unsafe { &Crew(ctx) }
	items := c.ids.get()
	for id in items {
		runtime.add_key(list, id)
	}
	runtime.patch_list[int](list, items, member_view)
}

fn member_view(ctx voidptr) View {
	mut row := unsafe { &ForRow[int](ctx) }
	mut c := unsafe { &Crew(row.ctx) }
	c.built << row.item.peek()
	mut ins := member_tpl.instance()
	bind_text_ctx(mut ins, 0, ctx, member_name)
	return ins.view()
}

fn member_name(ctx voidptr) string {
	mut row := unsafe { &ForRow[int](ctx) }
	mut c := unsafe { &Crew(row.ctx) }
	return c.names.get()[row.item.get()]
}

fn crew(left fn (mut c Crew)) (&Crew, View) {
	mut c := &Crew{
		open:  signal(true)
		ids:   signal([0, 1])
		names: signal(['ann', 'ben', 'cid', 'dan'])
		left:  left
	}
	mut ins := crew_tpl.instance()
	bind_event_ctx(mut ins, 0, voidptr(c), crew_left)
	bind_if_ctx(mut ins, 1, voidptr(c), crew_open, crew_list)
	c.view = ins.view()
	return c, c.view
}

// the handler changes the list: it starts again with the new items, and builds no row
// for an item that is no longer there (`names[3]` would be out of range)
fn test_a_list_changed_while_its_row_leaves_starts_again() {
	mut c, dom := crew(fn (mut c Crew) {
		c.names.set(['ann', 'ben', 'cid'])
		c.ids.set([2, 1])
	})
	dom.focus('p:nth-child(1) input')
	c.ids.set([1, 3])
	assert dom.html() == '<section><div><p><input>cid<!----></p><p><input>ben<!----></p><!----></div><!----></section>'
	assert c.built == [0, 1, 2]
}

// the handler puts the item back while its row leaves: that is a new row
fn test_an_item_put_back_while_its_row_leaves_gets_a_new_row() {
	mut c, dom := crew(fn (mut c Crew) {
		c.ids.set([0, 1])
	})
	dom.focus('p:nth-child(1) input')
	c.ids.set([1])
	assert dom.html() == '<section><div><p><input>ann<!----></p><p><input>ben<!----></p><!----></div><!----></section>'
	assert c.built == [0, 1, 0]
}

// the handler triggers what is around the list and changes nothing there: the list
// waits for that, and finishes
fn test_a_list_finishes_after_the_older_effects_its_handlers_trigger() {
	mut c, dom := crew(fn (mut c Crew) {
		c.open.set(true)
	})
	dom.focus('p:nth-child(1) input')
	c.ids.set([1, 3])
	assert dom.html() == '<section><div><p><input>ben<!----></p><p><input>dan<!----></p><!----></div><!----></section>'
}

// the handler disposes the whole view there and then
fn test_a_list_disposed_while_its_row_leaves_stops() {
	handles, listeners := runtime.live_handles(), runtime.live_listeners()
	mut c, dom := crew(fn (mut c Crew) {
		c.view.dispose()
	})
	dom.focus('p:nth-child(1) input')
	c.ids.set([1, 3])
	assert c.built == [0, 1]
	assert runtime.live_handles() == handles && runtime.live_listeners() == listeners
	assert c.ids.subscriber_count() == 0 && c.names.subscriber_count() == 0
}

// A browser without moveBefore also blurs the focused row when it moves: a handler runs
// between two moves. The other rows still get in order, unless the view is gone.
fn test_a_row_that_moves_may_run_a_handler() {
	runtime.moves_blur(true)
	defer {
		runtime.moves_blur(false)
	}
	mut c, dom := crew(fn (mut c Crew) {
		c.names.set(['Ann', 'Ben', 'Cid', 'Dan'])
	})
	c.ids.set([0, 1, 2, 3])
	dom.focus('p:nth-child(1) input')
	c.ids.set([3, 1, 2, 0]) // 3 and 0 move
	assert dom.text('div') == 'DanBenCidAnn'

	mut gone, page := crew(fn (mut c Crew) {
		c.view.dispose()
	})
	gone.ids.set([0, 1, 2, 3])
	page.focus('p:nth-child(4) input')
	gone.ids.set([3, 1, 2, 0]) // 3 is the first to move
	assert gone.ids.subscriber_count() == 0 && gone.names.subscriber_count() == 0
}

// the handler closes the @if around the list: the list stops, and nothing is left
fn test_a_list_whose_view_goes_away_while_its_row_leaves_stops() {
	mut c, mut dom := crew(fn (mut c Crew) {
		c.open.set(false)
	})
	dom.focus('p:nth-child(1) input')
	c.ids.set([1, 3])
	assert dom.html() == '<section><!----></section>'
	assert c.built == [0, 1]
	assert c.ids.subscriber_count() == 0 && c.names.subscriber_count() == 0
	c.open.set(true)
	assert dom.html() == '<section><div><p><input>ben<!----></p><p><input>dan<!----></p><!----></div><!----></section>'
}

// a list acts on a write before the bindings of its rows do, so a row may read
// another list by an index that is only valid while the row is there
fn test_a_list_runs_before_the_rows_it_makes() {
	mut c, dom := crew(fn (mut c Crew) {})
	c.names.set(['ann', 'ben']) // the names are read by the rows only
	vcsr.effect_ctx(crew_trim, voidptr(c))
	c.names.set(['ann'])
	assert dom.html() == '<section><div><p><input>ann<!----></p><!----></div><!----></section>'
}

// crew_trim keeps only the ids that have a name
fn crew_trim(ctx voidptr) {
	mut c := unsafe { &Crew(ctx) }
	n := c.names.get().len
	vcsr.untrack_begin()
	ids := c.ids.get()
	vcsr.untrack_end()
	c.ids.set(ids.filter(it < n))
}
