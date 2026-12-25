// The GENERATED booking.gen.v on the native mock, driven the way a user would: type,
// choose, check, press a key. The same is checked in Chrome by ../check.mjs.
module main

import vcsr.runtime

// lines is what each booking says
fn lines(v runtime.View) []string {
	return []string{len: v.count('.booked li'), init: v.text('.booked li:nth-child(${index + 1})').trim_string_right(' Cancel')}
}

fn test_a_field_has_the_type_of_its_signal() {
	mut b := Booking{}
	v := b.view()
	assert v.value_of('.guests') == '2' && v.value_of('.time') == '19:30'
	assert v.is_on('.place:nth-child(2) input') && !v.is_on('.asks input')
	assert v.text('.total') == 'Deposit: 15.00'

	v.input('.guests', '4')
	v.input('.deposit', '2.5')
	assert b.guests.get() == 4 && b.deposit.get() == 2.5 && v.text('.total') == 'Deposit: 10.00'
	v.input('.time', '21:00')
	assert b.time.get() == '21:00'
	v.check('.place:nth-child(4) input')
	assert b.place.get() == .bar && !v.is_on('.place:nth-child(2) input')
	v.check('.asks input')
	assert b.asks.get()
}

fn test_an_event_brings_what_was_typed() {
	mut b := Booking{}
	v := b.view()
	v.input('.voucher', 'vcsr')
	assert v.value_of('.voucher') == 'VCSR' && v.text('.total') == 'Deposit: 13.50'
}

fn test_disabled_is_there_or_not() {
	mut b := Booking{}
	v := b.view()
	assert v.count('.book[disabled]') == 1
	assert v.count('.time option') == 3 && v.count('.time option[disabled]') == 1
	v.click('.book') // the browser gives it no event
	assert lines(v) == []
	v.input('.name', 'Ana')
	assert v.count('.book[disabled]') == 0
	v.input('.guests', '13')
	assert v.count('.book[disabled]') == 1
}

fn test_enter_sends_the_form_and_escape_clears_it() {
	mut b := Booking{}
	v := b.view()
	v.input('.name', 'Ana')
	v.check('.asks input')
	v.input('.request', 'By the window')
	v.press('.name', 'Enter')
	assert lines(v) == ['Ana: 2 at 19:30, inside (By the window)']
	assert v.value_of('.name') == '' && v.count('.request') == 0

	v.input('.name', 'Bia')
	v.input('.guests', '3')
	v.input('.deposit', '2.5')
	v.press('.guests', 'Escape')
	assert v.value_of('.name') == '' && v.value_of('.guests') == '2' && v.value_of('.deposit') == '7.5'
}

fn test_cancel_takes_one_booking_away() {
	mut b := Booking{}
	v := b.view()
	for name in ['Ana', 'Bia', 'Caio'] {
		v.input('.name', name)
		v.click('.book')
	}
	v.click('.booked li:nth-child(2) .cancel')
	assert lines(v) == ['Ana: 2 at 19:30, inside', 'Caio: 2 at 19:30, inside']
}
