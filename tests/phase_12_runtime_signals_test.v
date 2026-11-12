// Phase 12 — the runtime's reactive core (vcsr.runtime, slice 1: signals).
//
// The generated view() binds each template slot to a closure that reads signals;
// a write must re-run exactly the effects (slot updates) that read it. These pin
// that fine-grained behavior, tested directly (no browser/DOM needed).
//
// `signal()` returns a heap `&Signal`, so a closure capturing it (V captures by
// value) shares the same instance — exactly how the generated binds capture it.
// The effect stack is a global, so run with:
//   v -enable-globals test tests/phase_12_runtime_signals_test.v
module main

import vcsr { effect, effect_handle, effect_handle_ctx, signal, untrack_begin, untrack_end }

fn test_get_set_update() {
	mut s := signal(10)
	assert s.get() == 10
	s.set(42)
	assert s.get() == 42
	s.update(fn (x int) int {
		return x + 1
	})
	assert s.get() == 43
}

fn test_effect_runs_immediately_and_on_change() {
	// A derived signal stands in for a slot's text binding: the effect reads
	// `count` and writes `doubled`; a write to count must re-run it.
	mut count := signal(2)
	mut doubled := signal(0)
	effect(fn [mut count, mut doubled] () {
		doubled.set(count.get() * 2)
	})
	assert doubled.peek() == 4 // ran once on creation
	count.set(5)
	assert doubled.peek() == 10 // re-ran on the write it depends on
	count.set(7)
	assert doubled.peek() == 14
}

fn test_effect_only_reruns_for_signals_it_read() {
	mut a := signal(1)
	mut b := signal(100)
	mut mirror := signal(0)
	effect(fn [mut a, mut mirror] () {
		mirror.set(a.get())
	})
	assert mirror.peek() == 1
	b.set(200) // b has no subscriber → must NOT re-run the effect that reads `a`
	assert mirror.peek() == 1
	a.set(2)
	assert mirror.peek() == 2
}

fn test_peek_does_not_subscribe() {
	mut s := signal(3)
	mut mirror := signal(0)
	effect(fn [mut s, mut mirror] () {
		mirror.set(s.peek()) // peek must NOT create a dependency
	})
	assert mirror.peek() == 3
	s.set(9)
	assert mirror.peek() == 3 // unchanged: peek didn't subscribe
}

fn test_string_signal() {
	mut name := signal('a')
	name.set('b')
	assert name.get() == 'b'
}

// A branchy effect (think an @if-guarded slot) must drop a dependency it stops
// reading — otherwise it re-fires on writes it no longer cares about.
fn test_stale_dependencies_are_dropped() {
	mut cond := signal(true)
	mut a := signal(1)
	mut runs := signal(0)
	effect(fn [mut cond, mut a, mut runs] () {
		if cond.get() {
			a.get() // a dependency only while cond is true
		}
		runs.update(fn (x int) int {
			return x + 1
		})
	})
	assert runs.peek() == 1
	a.set(2) // read this run → re-runs
	assert runs.peek() == 2
	cond.set(false) // re-runs; this run no longer reads `a`
	assert runs.peek() == 3
	a.set(3) // `a` is no longer a dependency → must NOT re-run
	assert runs.peek() == 3
}

// An owned effect can be disposed: after dispose it detaches and never re-runs
// (this is how a component instance releases its slot bindings on unmount).
fn test_dispose_detaches_effect() {
	mut s := signal(0)
	mut runs := signal(0)
	mut e := effect_handle(fn [mut s, mut runs] () {
		s.get()
		runs.update(fn (x int) int {
			return x + 1
		})
	})
	assert runs.peek() == 1
	s.set(1)
	assert runs.peek() == 2
	e.dispose()
	s.set(2) // disposed → must NOT re-run
	assert runs.peek() == 2
}

// --- untracked regions (what an @if / @for block builds its rows in) ---------

@[heap]
struct Probe {
mut:
	a          &vcsr.Signal[int] = unsafe { nil }
	b          &vcsr.Signal[int] = unsafe { nil }
	runs       int
	inner      &vcsr.Effect = unsafe { nil }
	inner_runs int
}

fn probe() &Probe {
	return &Probe{
		a: signal(1)
		b: signal(10)
	}
}

fn reads_b_untracked(ctx voidptr) {
	mut p := unsafe { &Probe(ctx) }
	p.a.get()
	untrack_begin()
	p.b.get()
	untrack_end()
	p.runs++
}

// a read between untrack_begin() and untrack_end() is not a dependency
fn test_untracked_read_does_not_subscribe() {
	mut p := probe()
	effect_handle_ctx(reads_b_untracked, voidptr(p))
	assert p.runs == 1
	assert p.a.subscriber_count() == 1
	assert p.b.subscriber_count() == 0
	p.b.set(11)
	assert p.runs == 1
	p.a.set(2)
	assert p.runs == 2
	assert p.b.subscriber_count() == 0
}

fn reads_b(ctx voidptr) {
	mut p := unsafe { &Probe(ctx) }
	p.b.get()
	p.inner_runs++
}

fn makes_inner_untracked(ctx voidptr) {
	mut p := unsafe { &Probe(ctx) }
	p.a.get()
	if p.inner != unsafe { nil } {
		p.inner.dispose()
	}
	untrack_begin()
	p.inner = effect_handle_ctx(reads_b, ctx)
	p.b.get() // after the inner run: still untracked for the outer effect
	untrack_end()
	p.runs++
}

// an effect created inside another effect's untracked region tracks its own
// reads (a row's bindings stay live), and the outer effect still tracks none
fn test_effect_created_in_untracked_region_tracks_its_own_reads() {
	mut p := probe()
	effect_handle_ctx(makes_inner_untracked, voidptr(p))
	assert p.runs == 1
	assert p.inner_runs == 1
	assert p.b.subscriber_count() == 1 // the inner effect only
	p.b.set(11)
	assert p.inner_runs == 2
	assert p.runs == 1
	p.a.set(2) // the outer effect re-runs: it replaces the inner one
	assert p.runs == 2
	assert p.inner_runs == 3
	assert p.b.subscriber_count() == 1
	assert p.a.subscriber_count() == 1
}

fn returns_inside_region(ctx voidptr) {
	mut p := unsafe { &Probe(ctx) }
	p.a.get()
	untrack_begin()
	p.runs++
	if p.runs == 1 {
		return // leaves the region open: the run's end must close it
	}
	untrack_end()
}

// a region an effect leaves open ends with that run, so later reads track
fn test_region_left_open_ends_with_the_run() {
	mut p := probe()
	effect_handle_ctx(returns_inside_region, voidptr(p))
	effect_handle_ctx(reads_b, voidptr(p))
	assert p.b.subscriber_count() == 1
	p.a.set(2)
	assert p.runs == 2
}

fn disposes_itself_then_reads(ctx voidptr) {
	mut p := unsafe { &Probe(ctx) }
	p.a.get()
	p.runs++
	if p.runs == 2 {
		p.inner.dispose() // the effect that is running
		p.b.get()
	}
}

// an effect disposed in the middle of its own run (a row whose binding removes
// the row) leaves no subscription behind: nothing would ever detach it
fn test_effect_disposed_mid_run_subscribes_to_nothing() {
	mut p := probe()
	p.inner = effect_handle_ctx(disposes_itself_then_reads, voidptr(p))
	assert p.a.subscriber_count() == 1
	p.a.set(2)
	assert p.runs == 2
	assert p.a.subscriber_count() == 0
	assert p.b.subscriber_count() == 0
	p.a.set(3)
	p.b.set(11)
	assert p.runs == 2
}

// --- an effect triggered by its own run -------------------------------------------

@[heap]
struct Trail {
mut:
	n    &vcsr.Signal[int] = unsafe { nil }
	log  []string
	stop int // the run stops setting `n` once it reaches this
}

fn sets_what_it_reads(ctx voidptr) {
	mut t := unsafe { &Trail(ctx) }
	n := t.n.get()
	t.log << 'start ${n}'
	if n < t.stop {
		t.n.set(n + 1)
	}
	t.log << 'end ${n}'
}

// an effect whose run sets a signal it reads runs again AFTER that run, never
// inside it: each run is whole (a block of rows relies on this)
fn test_effect_triggered_by_its_own_run_runs_again_after_it() {
	mut t := &Trail{
		n:    signal(0)
		stop: 2
	}
	effect_handle_ctx(sets_what_it_reads, voidptr(t))
	assert t.log == ['start 0', 'end 0', 'start 1', 'end 1', 'start 2', 'end 2']
	t.log = []
	t.n.set(5)
	assert t.log == ['start 5', 'end 5']
}

// an effect that never settles is stopped, not run forever
fn test_effect_that_never_settles_is_stopped() {
	mut t := &Trail{
		n:    signal(0)
		stop: 1_000_000
	}
	effect_handle_ctx(sets_what_it_reads, voidptr(t))
	assert t.log.len == 2 * 101 // the first run and 100 more, then it is stopped
	assert t.n.peek() == 101
}
