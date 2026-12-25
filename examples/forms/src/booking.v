// Booking — LOGIC only; the template is booking.html and its styles booking.css.
module main

import vcsr { Signal, signal }

enum Place {
	inside
	terrace
	bar
}

@[vcsr.Component]
struct Booking {
	places []Place  = [.inside, .terrace, .bar]
	times  []string = ['18:00', '19:30', '21:00']
	full   []string = ['18:00'] // no table left
mut:
	name    &Signal[string]   = signal('')
	guests  &Signal[int]      = signal(2)
	time    &Signal[string]   = signal('19:30')
	deposit &Signal[f64]      = signal(7.5)
	voucher &Signal[string]   = signal('')
	place   &Signal[Place]    = signal(Place.inside)
	asks    &Signal[bool]     = signal(false)
	request &Signal[string]   = signal('')
	booked  &Signal[[]string] = signal([]string{})
}

fn (mut b Booking) ready() bool {
	return b.name.get().trim_space() != '' && b.guests.get() > 0 && b.guests.get() <= 12
}

fn (mut b Booking) total() string {
	off := if b.voucher.get() == 'VCSR' { 0.9 } else { 1.0 }
	return '${b.guests.get() * b.deposit.get() * off:.2f}'
}

fn (mut b Booking) book() {
	mut line := '${b.name.get().trim_space()}: ${b.guests.get()} at ${b.time.get()}, ${b.place.get()}'
	if b.asks.get() && b.request.get() != '' {
		line += ' (${b.request.get()})'
	}
	mut booked := b.booked.get().clone()
	booked << line
	b.booked.set(booked)
	b.clear()
}

fn (mut b Booking) cancel(i int) {
	mut booked := b.booked.get().clone()
	booked.delete(i)
	b.booked.set(booked)
}

fn (mut b Booking) clear() {
	b.name.set('')
	b.guests.set(2)
	b.time.set('19:30')
	b.deposit.set(7.5)
	b.voucher.set('')
	b.place.set(.inside)
	b.asks.set(false)
	b.request.set('')
}
