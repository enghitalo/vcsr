// The reactive core of the vcsr runtime: fine-grained signals.
//
// A Signal holds a value plus the set of effects that have read it. Reading
// inside a running effect subscribes that effect; writing re-runs exactly its
// subscribers — O(live dependents), no diff, no virtual DOM. This is the
// machinery the generated `view()` binds slots to (see vcsr.runtime).
//
// Dependencies are tracked DYNAMICALLY: each run of an effect first detaches it
// from the signals it read last time, then re-attaches only to the ones it
// reads this time. So an effect whose expression branches (e.g. an `@if` guard,
// or `cond ? a : b`) never keeps a phantom dependency on a signal it stopped
// reading. Effects are also disposable, so a component instance can detach all
// of its slot bindings on unmount instead of leaking them onto long-lived
// signals (an unbounded memory + CPU leak otherwise).
//
// CLOSURE-FREE BY CONSTRUCTION (so it runs on wasm). An effect is a TOP-LEVEL
// function + a context pointer — never a capturing closure. V 0.5.3 makes those
// (`fn [x] () {...}`) with machine code that it writes at run time, which wasm
// forbids: such a closure validates but TRAPS when called (`table index is out of
// bounds`). A newer V has room for 256 of each type on wasm, and nothing gives one
// back, so a page would run out of them. So the primitives codegen targets —
// `effect_ctx`/`effect_handle_ctx` and the per-signal detach — take an explicit
// `voidptr` context and a top-level `fn`, which lower to plain function-table
// indices that run everywhere. (`effect`/`effect_handle` keep the ergonomic
// closure form for hand-written NATIVE code and tests; they box the closure and
// are not wasm-portable.) See docs/WASM-PATHS-ANALYSIS.md §2.1.
//
// The "currently running effect" is a global stack — vcsr targets a
// single-threaded wasm guest, so this needs `-enable-globals` (natural for the
// wasm target; pass it to `v test` for the native runtime tests).
module vcsr

// Cleanup detaches one subscribed signal from an effect on the effect's next run
// (dynamic dependency tracking) or on dispose. It is closure-free: `sig` is the
// type-erased `&Signal[T]` and `detach` is a monomorphized `unsubscribe_signal[T]`
// (a plain function-table index, so it works on wasm).
struct Cleanup {
	sig    voidptr
	detach fn (sig voidptr, e &Effect) = unsafe { nil }
}

// ClosureBox keeps a closure alive behind the closure-FREE Effect.action ABI, so
// the ergonomic `effect`/`effect_handle` (native-only) still work. The typed
// reference on Effect (`box`) keeps the GC from collecting it.
@[heap]
struct ClosureBox {
	f fn () = unsafe { nil }
}

// Effect is a reactive computation re-run whenever a signal it read changes.
// `action(ctx)` is a top-level fn + its context (no captures — see the module
// doc). It remembers how to detach from its current dependencies (one Cleanup per
// subscribed signal), so a re-run can drop dependencies it no longer reads and an
// owner can dispose it entirely.
@[heap]
pub struct Effect {
mut:
	order    u64 // when it runs among the effects one write triggers (see new_effect)
	action   fn (ctx voidptr) = unsafe { nil }
	ctx      voidptr
	box      &ClosureBox = unsafe { nil } // set only by the closure-API conveniences
	cleanups []Cleanup // detach records for the signals subscribed on the last run
	disposed bool
	stopped  bool // it never settles: the current flush runs it no more
}

// Loop counts the times effect `order` sent a flush back: its run triggered that
// effect again, or an older one. Effects that never settle keep doing that.
struct Loop {
	order u64
mut:
	turns int
}

// max_turns is how many turns of one loop a flush runs before it stops the effect
// that closes it.
const max_turns = 1000

// max_turns_back bounds a whole flush, for a loop closed by a new effect each time
// (one of a row that every turn builds again). It is far above what one write to
// a long list needs.
const max_turns_back = 100_000

// view_order is added to the order of the effects that patch the page, so they
// run after the ones that only compute state.
const view_order = u64(1) << 63

__global (
	vcsr_effect_count u64 // effects created so far
	vcsr_effect_stack []&Effect
	vcsr_queue        []&Effect // triggered effects, by order; those before vcsr_queue_head have run
	vcsr_queue_head   int
	vcsr_loops        []Loop // the loops of the current flush, the newest closing effect first
	vcsr_flushing     bool // effects are running: a write only queues what it triggers
	vcsr_after        []AfterFlush // what waits for the effects to settle (see after_flush)
	vcsr_after_runs   bool
	vcsr_collected    &[]&Effect = unsafe { nil } // while effects_into() runs, and no effect inside it
	vcsr_untracked    int // >0 inside untrack_begin()/untrack_end(): reads do not subscribe
	vcsr_changes      int // >0 inside change_begin()/change_end()
	vcsr_change       u32 // counts the changes: a write, and all that comes of it
	vcsr_before       int // >0 while reads give what was there before the change (see Prop.get)
)

// AfterFlush is an action that waits for the effects to settle.
struct AfterFlush {
	run fn (ctx voidptr) = unsafe { nil }
	ctx voidptr
}

// after_flush runs `run(ctx)` once the change that is going on is over, with every effect that
// is running or queued: right away, if there is none. What `run` writes is a write like any other.
pub fn after_flush(run fn (ctx voidptr), ctx voidptr) {
	vcsr_after << AfterFlush{
		run: run
		ctx: ctx
	}
	settle()
}

// settle runs what waits for the effects, in the order it came, and then what came of that. It
// stops after max_turns of these: two pages that send the user to each other never settle.
fn settle() {
	if changing() || vcsr_after_runs {
		return
	}
	vcsr_after_runs = true
	mut turns := 0
	mut end := vcsr_after.len // of this turn
	for i := 0; i < vcsr_after.len; i++ {
		if i == end {
			end = vcsr_after.len
			turns++
			if turns == max_turns {
				eprintln('vcsr: what is done once a component is on the page brought another one ${max_turns} times, and stops here (does a page visit one that visits it back?)')
				break
			}
		}
		a := vcsr_after[i]
		a.run(a.ctx)
	}
	vcsr_after.clear()
	vcsr_after_runs = false
}

// untrack_begin opens a region in which Signal.get() does NOT subscribe the
// running effect (closure-free `untrack`: pair it with untrack_end). Regions
// nest. An effect that is created or re-run inside the region still tracks its
// OWN reads — run_tracked resets the depth for the run and restores it after.
pub fn untrack_begin() {
	vcsr_untracked++
}

// untrack_end closes the region opened by the matching untrack_begin.
pub fn untrack_end() {
	vcsr_untracked--
}

// changing reports whether a change is going on: a write whose effects have not all run yet,
// or something that is taken off the page.
fn changing() bool {
	return vcsr_flushing || vcsr_changes > 0
}

// new_change says that what is written from here on is another change, unless it is a part of
// one that is going on.
fn new_change() {
	if !changing() {
		vcsr_change++
	}
}

// change_begin opens a region that is one change: what a view does as it leaves the page.
// The effects of what is written in it wait for its end, because until then a part of the
// view may be left without the @if that guards it. Regions nest.
pub fn change_begin() {
	new_change()
	vcsr_changes++
}

// change_end closes the region opened by the matching change_begin.
pub fn change_end() {
	vcsr_changes--
	flush()
}

// Signal[T] is a reactive cell: a value plus its subscriber effects.
//
// It is there to be shared, so whoever has a reference to it may write it, `mut` or not: a
// field of a component, a constant of the app, what a function returns. This also keeps V
// (0.5.3 and later) from working on a copy: that is what it gives a method with a `mut`
// receiver in `saved().get()`, if the signal holds a list, a map or a reference.
pub struct Signal[T] {
mut:
	val    T
	before T         // the value before the change that wrote it last…
	change u32       // …which is this one (see vcsr_change)
	subs   []&Effect // oldest first (by Effect.order)
}

// signal creates a reactive cell holding `v`. It returns a HEAP reference so the
// cell has a stable identity: everything that reads it (a slot's effect context)
// holds this same pointer, so reads and writes hit the same instance — which is
// what makes reactivity survive being wired into slot bindings.
pub fn signal[T](v T) &Signal[T] {
	return &Signal[T]{
		val:    v
		before: v
	}
}

// get reads the value and subscribes the currently-running effect (if any, and
// not inside an untracked region), recording on that effect how to unsubscribe
// again — so a later run that stops reading this signal can drop the
// dependency. The cleanup is closure-free: it stores `voidptr(s)` plus
// `unsubscribe_signal[T]` (a top-level generic fn). An effect disposed in the
// middle of its own run subscribes to nothing more: nothing would detach it.
pub fn (s &Signal[T]) get() T {
	if vcsr_untracked == 0 && vcsr_effect_stack.len > 0 {
		mut e := vcsr_effect_stack.last()
		if !e.disposed {
			i := s.position(e)
			if i == s.subs.len || s.subs[i].order != e.order {
				mut cell := unsafe { &Signal[T](voidptr(s)) }
				cell.subs.insert(i, e)
				e.cleanups << Cleanup{
					sig:    voidptr(s)
					detach: unsubscribe_signal[T]
				}
			}
		}
	}
	return s.peek()
}

// position is where effect `e` is, or belongs, among the subscribers: the index
// of the first one that is not older than it.
fn (s &Signal[T]) position(e &Effect) int {
	mut lo := 0
	mut hi := s.subs.len
	for lo < hi {
		mid := (lo + hi) / 2
		if s.subs[mid].order < e.order {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

// peek reads the value WITHOUT subscribing — use when you don't want a dependency.
pub fn (s &Signal[T]) peek() T {
	return if vcsr_before > 0 && s.change == vcsr_change { s.before } else { s.val }
}

// subscriber_count is how many effects are subscribed to this signal right now:
// what a teardown must bring back down (a view that leaks its effects shows up
// here), so tests can check it.
pub fn (s &Signal[T]) subscriber_count() int {
	return s.subs.len
}

// unsubscribe removes effect `e` from this signal's subscribers.
fn (s &Signal[T]) unsubscribe(e &Effect) {
	i := s.position(e)
	if i < s.subs.len && s.subs[i].order == e.order {
		mut cell := unsafe { &Signal[T](voidptr(s)) }
		cell.subs.delete(i)
	}
}

// unsubscribe_signal is the closure-free detach stored in a Cleanup: it casts the
// type-erased signal pointer back to `&Signal[T]` and unsubscribes `e`. Referenced
// as a value (`unsubscribe_signal[T]`) it is a plain function-table index, so it
// runs on wasm where a capturing-closure cleanup would trap.
fn unsubscribe_signal[T](sig voidptr, e &Effect) {
	s := unsafe { &Signal[T](sig) }
	s.unsubscribe(e)
}

// set writes the value and re-runs every subscribed effect before it returns.
//
// Effects run by order, whatever order the writes came in: the ones that only
// compute state, then the ones that patch the page, each group oldest first. A
// write made while effects run (by an effect, or by a handler that a node leaving
// the page fires) queues its effects with the rest, and those of one made while a
// view leaves the page run when it has left. So an @if, which is older than
// the row it builds, always acts before that row's bindings do: under
// `@if="items.len > 0"`, `{{ items[0] }}` never runs on an empty list.
pub fn (s &Signal[T]) set(v T) {
	mut cell := unsafe { &Signal[T](voidptr(s)) }
	new_change()
	if s.change != vcsr_change {
		cell.before = s.val
		cell.change = vcsr_change
	}
	cell.val = v
	for e in s.subs {
		queue_effect(e)
	}
	flush()
}

// update sets the value from a function of the current one.
pub fn (s &Signal[T]) update(f fn (T) T) {
	s.set(f(s.val))
}

// new_effect makes an effect that has not run yet. `base` is 0, or view_order.
fn new_effect(base u64, action fn (ctx voidptr), ctx voidptr, box &ClosureBox) &Effect {
	vcsr_effect_count++
	of_view := vcsr_collected != unsafe { nil } && base == 0
	e := &Effect{
		order:  if of_view { view_order } else { base } + vcsr_effect_count
		action: action
		ctx:    ctx
		box:    box
	}
	if of_view {
		mut into := unsafe { vcsr_collected }
		into << e
	}
	return e
}

// effects_into runs `run(ctx)` and adds each effect it makes to those of a view, which
// disposes them, as soon as it is made: `run` may take that view away. Those that other
// effects make because of what it writes are not the view's. Its own run in the order of the
// effects that patch the page: an @if around the view goes first, and may take it away.
pub fn effects_into(mut effects []&Effect, run fn (ctx voidptr), ctx voidptr) {
	vcsr_collected = unsafe { &effects }
	run(ctx)
	vcsr_collected = unsafe { nil }
}

// --- effects: closure-free (codegen target) ---------------------------------

// effect_ctx runs `action(ctx)` immediately, tracking the signals it reads, and
// re-runs it whenever any of them changes. `action` is a top-level fn and `ctx`
// its context — closure-free, so it runs on wasm. Use effect_handle_ctx to get a
// disposable handle.
pub fn effect_ctx(action fn (ctx voidptr), ctx voidptr) {
	mut e := new_effect(0, action, ctx, unsafe { nil })
	start(mut e)
}

// effect_handle_ctx is effect_ctx that returns the &Effect, so an owner (a
// component instance) can dispose it on unmount — see (mut Effect) dispose.
pub fn effect_handle_ctx(action fn (ctx voidptr), ctx voidptr) &Effect {
	mut e := new_effect(0, action, ctx, unsafe { nil })
	start(mut e)
	return e
}

// view_effect_ctx is effect_handle_ctx for an effect that patches the page (what
// the runtime binds a slot with): it runs after the effects that compute state.
pub fn view_effect_ctx(action fn (ctx voidptr), ctx voidptr) &Effect {
	mut e := new_effect(view_order, action, ctx, unsafe { nil })
	start(mut e)
	return e
}

// --- effects: closure convenience (NATIVE only — boxes a closure) -----------

// effect runs `f` immediately, tracking the signals it reads, and re-runs it on
// change. ERGONOMIC NATIVE FORM: `f` may capture, so it is NOT wasm-portable
// (a captured closure traps on wasm — see the module doc). Codegen emits
// effect_ctx instead; use this for hand-written components/tests/SSR.
pub fn effect(f fn ()) {
	mut box := &ClosureBox{
		f: f
	}
	mut e := new_effect(0, run_closure_box, voidptr(box), box)
	start(mut e)
}

// effect_handle is effect() that returns the &Effect for disposal. Same native-only
// caveat as effect().
pub fn effect_handle(f fn ()) &Effect {
	mut box := &ClosureBox{
		f: f
	}
	mut e := new_effect(0, run_closure_box, voidptr(box), box)
	start(mut e)
	return e
}

// view_effect is effect_handle for an effect that patches the page.
pub fn view_effect(f fn ()) &Effect {
	mut box := &ClosureBox{
		f: f
	}
	mut e := new_effect(view_order, run_closure_box, voidptr(box), box)
	start(mut e)
	return e
}

// run_closure_box is the top-level action that runs a boxed closure.
fn run_closure_box(ctx voidptr) {
	b := unsafe { &ClosureBox(ctx) }
	b.f()
}

// start gives a new effect its first run, right away. What that run writes is
// queued like any write made while effects run.
fn start(mut e Effect) {
	outermost := !vcsr_flushing
	new_change()
	vcsr_flushing = true
	run_tracked(mut e)
	if outermost {
		vcsr_flushing = false
		flush()
	}
}

// queue_effect puts `e` among the effects to run, unless it is waiting there.
fn queue_effect(e &Effect) {
	mut lo := vcsr_queue_head
	mut hi := vcsr_queue.len
	for lo < hi {
		mid := (lo + hi) / 2
		if vcsr_queue[mid].order < e.order {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	if lo == vcsr_queue.len || vcsr_queue[lo].order != e.order {
		vcsr_queue.insert(lo, e)
	}
}

// flush runs the queued effects, and the ones they queue, until none is left.
// While a change is going on it does nothing: the end of that one gets to them.
fn flush() {
	if changing() {
		return
	}
	vcsr_flushing = true
	mut turns_back := 0
	for vcsr_queue_head < vcsr_queue.len {
		mut e := vcsr_queue[vcsr_queue_head]
		vcsr_queue_head++
		if e.stopped {
			continue
		}
		run_tracked(mut e)
		// everything older had run, so what waits before `e` now, `e` triggered
		if vcsr_queue_head == vcsr_queue.len || vcsr_queue[vcsr_queue_head].order > e.order {
			continue
		}
		if count_turn(e.order) == max_turns {
			e.stopped = true
			eprintln('vcsr: an effect triggered itself ${max_turns} times for one write and stops here (does it set a signal it reads?)')
		}
		turns_back++
		if turns_back == max_turns_back {
			eprintln('vcsr: the effects of one write never settle: each runs at most once more (does a binding set a signal its @if reads?)')
		}
		if turns_back >= max_turns_back {
			// no more turning back; what is ahead still runs, or the page would
			// not show the state the loop left
			for vcsr_queue_head < vcsr_queue.len && vcsr_queue[vcsr_queue_head].order <= e.order {
				vcsr_queue_head++
			}
		}
	}
	for mut e in vcsr_queue {
		e.stopped = false
	}
	vcsr_loops.clear()
	vcsr_queue.clear()
	vcsr_queue_head = 0
	vcsr_flushing = false
	settle()
}

// count_turn counts one more turn of the loop effect `order` closes, and says how
// many it has had. The counts of older effects start again: they ran inside this
// loop, so they are not what keeps it going.
fn count_turn(order u64) int {
	for vcsr_loops.len > 0 && vcsr_loops.last().order < order {
		vcsr_loops.pop()
	}
	if vcsr_loops.len == 0 || vcsr_loops.last().order != order {
		vcsr_loops << Loop{
			order: order
		}
	}
	vcsr_loops[vcsr_loops.len - 1].turns++
	return vcsr_loops.last().turns
}

// interrupted is for an effect that lets handlers run in the middle of its work: it
// says whether what they wrote triggered the running effect itself, or one that goes
// before it. The caller then stops there, because what it was about to do may rest on
// a state that is over: the effect is queued, and starts again in its turn.
pub fn interrupted() bool {
	e := vcsr_effect_stack.last()
	if vcsr_queue_head == vcsr_queue.len || vcsr_queue[vcsr_queue_head].order > e.order {
		return false
	}
	queue_effect(e)
	return true
}

// run_tracked detaches `e` from its previous dependencies, then runs it as the
// active effect so its reads re-subscribe it — dynamic dependency tracking.
fn run_tracked(mut e Effect) {
	if e.disposed {
		return
	}
	for c in e.cleanups {
		c.detach(c.sig, e)
	}
	e.cleanups.clear()
	// An effect always tracks its own reads, even when it is created or
	// re-run from inside another effect's untracked region.
	saved_untracked, saved_collected, saved_before := vcsr_untracked, vcsr_collected, vcsr_before
	vcsr_untracked, vcsr_before = 0, 0
	vcsr_collected = unsafe { nil }
	push_effect(e)
	e.action(e.ctx)
	vcsr_effect_stack.pop()
	vcsr_untracked = saved_untracked
	vcsr_collected = saved_collected
	vcsr_before = saved_before
}

// push_effect makes `e` the running effect. It takes `&Effect` rather than
// pushing the `mut e Effect` param directly: V's transformer can mistake that
// param for a by-value Effect when a generic `Signal[T]` method calling
// run_tracked is instantiated from another module, and "heap-escape" it into a
// garbage copy (memdup of the pointer variable) — so `get()` would subscribe
// that copy instead of `e`, and the next `set()` calls a nil action.
fn push_effect(e &Effect) {
	vcsr_effect_stack << e
}

// dispose detaches the effect from every signal it reads and stops it re-running.
// A component instance disposes its slot effects on unmount (see runtime.dispose).
pub fn (mut e Effect) dispose() {
	for c in e.cleanups {
		c.detach(c.sig, e)
	}
	e.cleanups = []
	e.disposed = true
}
