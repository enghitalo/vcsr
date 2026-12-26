// @for: a list of rows, one per item.
//
// The list is an effect. When its source changes it matches the items with the
// rows that are on the page, by key: a row whose item is gone leaves, a row whose
// item is still there is kept (it moves if it has to, and its bindings follow the
// new item), and an item without a row gets a new one. So a kept row keeps its
// elements, and with them what the user typed. A row that moves keeps the focus and
// where it is scrolled to as well, if the browser has moveBefore.
//
// A row's bindings read the item and its index from signals of the row (see ForRow),
// so they are patched like any other binding.
//
// The type of the items is known only to the generated code, so the part that
// depends on it (patch_list, and making or updating a ForRow) is generic and small;
// matching and moving rows is not.
module runtime

import vcsr

// ForRow is one row of a @for: the context its bindings take. `ctx` is what the list
// is in: the component, or the row of the @for around it. (It is not called Row: V can
// take an app's own Row for it.)
@[heap]
pub struct ForRow[T] {
pub:
	ctx voidptr
pub mut:
	item  &vcsr.Signal[T]   = unsafe { nil }
	index &vcsr.Signal[int] = unsafe { nil }
}

// RowKey is what a :key expression gave for an item: an integer as `num`, anything
// else as `text`. All the keys of a list have the same type.
struct RowKey {
	num  u64
	text string
}

fn (k RowKey) same(other RowKey) bool {
	return k.num == other.num && k.text == other.text
}

fn (k RowKey) hash() u64 {
	mut h := (k.num ^ (k.num >> 32)) * 0x9E3779B97F4A7C15
	for c in k.text {
		h = (h ^ u64(c)) * 0x100000001B3
	}
	return h ^ (h >> 29)
}

// PlacedRow is a row that is on the page. (V 0.5.3 takes a type of the app for one of the
// runtime's with the same name, so the names here are not those an app would use.)
struct PlacedRow {
	key RowKey
	row voidptr // its &ForRow[T]
mut:
	view View
}

@[heap]
struct ListBind {
	own    &Owned // the view it is in
	anchor NodeRef
	ctx    voidptr
	read   fn (ctx voidptr, list voidptr) = unsafe { nil }
mut:
	keys []RowKey    // the keys of the items being patched in; none without a :key
	rows []PlacedRow // the rows on the page, in order
	gone bool        // the view that holds this block was disposed
}

// bind_list_ctx renders a @for at anchor `i`. `read(ctx, list)` evaluates the
// source and hands its items over: their keys first, if it has a :key (add_key),
// then patch_list.
pub fn bind_list_ctx(mut ins Instance, i int, ctx voidptr, read fn (ctx voidptr, list voidptr)) {
	b := &ListBind{
		own:    ins.own
		anchor: ins.own.slots[i]
		ctx:    ctx
		read:   read
	}
	ins.own.blocks << Block{
		enter: enter_list
		drop:  drop_list
		p:     voidptr(b)
	}
	ins.own.effects << vcsr.view_effect_ctx(read_list, voidptr(b))
}

fn read_list(p voidptr) {
	mut b := unsafe { &ListBind(p) }
	b.keys.clear()
	b.read(b.ctx, p)
}

fn enter_list(p voidptr) {
	mut b := unsafe { &ListBind(p) }
	for mut r in b.rows {
		r.view.own.enter()
	}
}

// drop_list is what the view that holds the list does when it goes away. The rows
// leave the page with that view, so they are not taken off it here.
fn drop_list(p voidptr) {
	mut b := unsafe { &ListBind(p) }
	b.gone = true
	for mut r in b.rows {
		r.view.own.drop(r.view.root, false)
	}
	b.rows = []
}

// range is the items of a @for over a range: `0..n`.
pub fn range(from int, to int) []int {
	mut items := []int{cap: if to > from { to - from } else { 0 }}
	for i in from .. to {
		items << i
	}
	return items
}

// add_key gives the key of the next item of `list`.
pub fn add_key[K](list voidptr, k K) {
	mut b := unsafe { &ListBind(list) }
	$if K is string {
		b.keys << RowKey{
			text: k
		}
	} $else $if K is $int {
		b.keys << RowKey{
			num: u64(k)
		}
	} $else {
		b.keys << RowKey{
			text: '${k}'
		}
	}
}

// patch_list makes the rows on the page the ones of `items`. `build(row)` makes the
// view of a new row, given its &ForRow[T].
pub fn patch_list[T](list voidptr, items []T, build fn (row voidptr) View) {
	mut b := unsafe { &ListBind(list) }
	from := b.match_rows(items.len)
	mut old := b.rows
	if !b.drop_rows(from) {
		unsafe {
			if b.rows.data != old.data {
				old.free()
			}
			from.free()
		}
		return
	}
	mut rows := []PlacedRow{cap: items.len}
	for i, item in items {
		if from[i] >= 0 {
			mut row := unsafe { &ForRow[T](old[from[i]].row) }
			if !same_item[T](row.item.peek(), item) {
				row.item.set(item)
			}
			if row.index.peek() != i {
				row.index.set(i)
			}
			rows << old[from[i]]
			continue
		}
		row := &ForRow[T]{
			ctx:   b.ctx
			item:  vcsr.signal[T](item)
			index: vcsr.signal[int](i)
		}
		// as in patch_if: what building a row reads is no reason to read the list again
		vcsr.untrack_begin()
		view := build(voidptr(row))
		vcsr.untrack_end()
		rows << PlacedRow{
			key:  if b.keys.len > 0 { b.keys[i] } else { RowKey{} }
			row:  voidptr(row)
			view: view
		}
	}
	if b.rows.data != old.data {
		unsafe { b.rows.free() }
	}
	b.rows = rows
	b.place(from)
	if b.own.live {
		for mut r in b.rows {
			r.view.own.enter() // a row that stays has entered already
		}
	}
	unsafe {
		old.free()
		from.free()
	}
}

// same_item reports whether both items are known to be the same, so that the row of one
// shows the other as it is. An item that holds anything but plain values is not: what is
// behind a reference, or in an array, may have changed in place.
fn same_item[T](a T, b T) bool {
	$if T is string {
		return a == b
	} $else $if T is $int {
		return a == b
	} $else $if T is $float {
		return a == b
	} $else $if T is bool {
		return a == b
	} $else $if T is $enum {
		return a == b
	} $else $if T is $struct {
		mut same := true
		$for f in T.fields {
			$if f.typ is string {
				same = same && a.$(f.name) == b.$(f.name)
			} $else $if f.typ is $int {
				same = same && a.$(f.name) == b.$(f.name)
			} $else $if f.typ is $float {
				same = same && a.$(f.name) == b.$(f.name)
			} $else $if f.typ is bool {
				same = same && a.$(f.name) == b.$(f.name)
			} $else $if f.typ is $enum {
				same = same && a.$(f.name) == b.$(f.name)
			} $else {
				same = false
			}
		}
		return same
	} $else {
		return false
	}
}

// match_rows says which row each of the `n` items keeps (an index into b.rows, or
// -1: it needs a new one). With a :key it is the row that has the item's key,
// without one the row at the item's place. No row is kept twice.
fn (b &ListBind) match_rows(n int) []int {
	mut from := []int{len: n, init: -1}
	if b.keys.len == 0 {
		for i := 0; i < n && i < b.rows.len; i++ {
			from[i] = i
		}
		return from
	}
	// most writes leave the start and the end of a list as they were
	mut lo := 0
	for lo < n && lo < b.rows.len && b.rows[lo].key.same(b.keys[lo]) {
		from[lo] = lo
		lo++
	}
	mut hi := n
	mut end := b.rows.len
	for hi > lo && end > lo && b.rows[end - 1].key.same(b.keys[hi - 1]) {
		hi--
		end--
		from[hi] = end
	}
	if lo == hi || lo == end {
		return from
	}
	// between them, look the keys up in a hash table of the rows: `head` is the
	// first row of each bucket and `next` the one after a row (rows are counted
	// from `lo`)
	mut size := 16
	for size < 2 * (end - lo) {
		size *= 2
	}
	mut head := []int{len: size, init: -1}
	mut next := []int{len: end - lo}
	for j := end - 1; j >= lo; j-- {
		h := int(b.rows[j].key.hash() & u64(size - 1))
		next[j - lo] = head[h]
		head[h] = j
	}
	for i in lo .. hi {
		h := int(b.keys[i].hash() & u64(size - 1))
		mut prev := -1
		mut j := head[h]
		for j >= 0 && !b.rows[j].key.same(b.keys[i]) {
			prev = j
			j = next[j - lo]
		}
		if j < 0 {
			continue
		}
		from[i] = j
		// out of the table: a second item with this key is another row
		if prev < 0 {
			head[h] = next[j - lo]
		} else {
			next[prev - lo] = next[j - lo]
		}
	}
	unsafe {
		head.free()
		next.free()
	}
	return from
}

// drop_rows takes the rows no item keeps off the page. It returns false when the
// list has to stop there: that can run handlers elsewhere (see patch_if), and one of
// them disposed the view the list is in, or wrote what the list or an effect before
// it reads.
fn (mut b ListBind) drop_rows(from []int) bool {
	mut kept := []bool{len: b.rows.len}
	mut n := 0
	for j in from {
		if j >= 0 {
			kept[j] = true
			n++
		}
	}
	if n == b.rows.len {
		unsafe { kept.free() }
		return true
	}
	mut stay := []PlacedRow{cap: n}
	mut leave := []PlacedRow{cap: b.rows.len - n}
	for j, r in b.rows {
		if kept[j] {
			stay << r
		} else {
			leave << r
		}
	}
	b.rows = stay
	for mut r in leave {
		r.view.dispose()
	}
	unsafe {
		kept.free()
		leave.free()
	}
	return !b.gone && !vcsr.interrupted()
}

// place puts the rows on the page in the order of b.rows, moving as few as it can:
// the longest run of rows that are in order already stays where it is, and the
// others go right before the next row that stays.
fn (mut b ListBind) place(from []int) {
	stays := longest_run(from)
	mut next := 0
	for i := 0; i < stays.len; i++ {
		if next < i {
			next = i
		}
		for next < stays.len && !stays[next] {
			next++
		}
		if next == i {
			continue
		}
		at := if next < stays.len { b.rows[next].view.root } else { b.anchor }
		dom_insert_before(b.rows[i].view.root, at)
		// a browser without moveBefore blurs a focused row that moves, and the
		// handler that runs may dispose the view the list is in
		if b.gone {
			break
		}
	}
	unsafe { stays.free() }
}

// longest_run marks a longest run of values of `from` that increase, skipping the
// negative ones: the rows that can stay while the others move around them.
fn longest_run(from []int) []bool {
	mut ends := []int{cap: from.len} // ends[k]: where the run of k + 1 values with the lowest end ends
	mut prev := []int{len: from.len, init: -1} // the value before each one in its run
	for i, v in from {
		if v < 0 {
			continue
		}
		mut lo := 0
		mut hi := ends.len
		for lo < hi {
			mid := (lo + hi) / 2
			if from[ends[mid]] < v {
				lo = mid + 1
			} else {
				hi = mid
			}
		}
		if lo > 0 {
			prev[i] = ends[lo - 1]
		}
		if lo == ends.len {
			ends << i
		} else {
			ends[lo] = i
		}
	}
	mut stays := []bool{len: from.len}
	mut i := if ends.len > 0 { ends.last() } else { -1 }
	for i >= 0 {
		stays[i] = true
		i = prev[i]
	}
	unsafe {
		ends.free()
		prev.free()
	}
	return stays
}
