// Library — V's own library in the browser, a line of the page for each part of it. What
// must be the same everywhere is in ../lines.txt, for the native test (library_test.v) and
// for Chrome (../check.mjs). What a page gives the program (the time, random numbers, the
// console: see runtime/vcsr_host.js) is checked against the page.
module main

import arrays
import crypto.rand as secure
import crypto.sha256
import encoding.base64
import json2
import math
import math.big
import net.urllib
import os
import rand
import regex
import strings
import time
import vcsr { Signal, signal }

struct City {
	name   string
	people int
	area   f64
	tags   []string
}

interface Shape {
	area() f64
}

struct Square {
	side f64
}

struct Circle {
	radius f64
}

type Word = City | int | string

@[vcsr.Component]
struct Library {
	born  i64            = time.now().unix_milli()
	watch time.StopWatch = time.new_stopwatch()
	ids   []int          = []int{len: 4, init: rand.intn(1_000_000) or { -1 }}
	token string         = (secure.bytes(300) or { [] }).hex()
mut:
	now    &Signal[string] = signal('')
	waited &Signal[i64]    = signal(i64(-1))
	file   &Signal[string] = signal('')
}

fn (s Square) area() f64 {
	return s.side * s.side
}

fn (c Circle) area() f64 {
	return math.pi * c.radius * c.radius
}

fn (l &Library) json() string {
	city := json2.decode[City]('{"name": "S\\u00e3o Roque", "people": 91016, "area": 306.9, "tags": ["wine", "sp"]}') or {
		return err.msg()
	}
	return json2.encode(City{ ...city, people: city.people + 1 })
}

fn (l &Library) maps() string {
	mut seen := map[string]int{}
	for word in 'the cat and the dog'.split(' ') {
		seen[word]++
	}
	return '${seen} ${'cat' in seen} ${'cow' in seen}'
}

fn (l &Library) sorting() string {
	mut words := ['pear', 'fig', 'apple', 'kiwi']
	words.sort_with_compare(fn (a &string, b &string) int {
		return if a.len == b.len { compare_strings(a, b) } else { a.len - b.len }
	})
	return '${words} ${words.sorted(a > b)}'
}

fn (l &Library) types() string {
	shapes := [Shape(Square{1.5}), Circle{1}]
	words := [Word(7), 'seven', City{
		name: 'Itu'
	}]
	kinds := words.map(match it {
		int { 'int ${it}' }
		string { 'string ${it}' }
		City { 'City ${it.name}' }
	})
	return '${shapes.map('${it.area():.3f}')} ${kinds}'
}

fn (l &Library) numbers() string {
	return '${math.sqrt(2)} ${1.0 / 3:.4f} ${1e21} ${u64(1) << 63} ${-7 / 2} ${big.integer_from_int(2).pow(100)} ${arrays.sum([
		1,
		2,
		3,
	]) or { 0 }}'
}

fn (l &Library) texts() string {
	mut re := regex.regex_opt(r'\d+') or { return err.msg() }
	mut sb := strings.new_builder(16)
	sb.write_string('built')
	sb.write_rune(`é`)
	return '${re.find_all_str('a12b345')} ${sb.str()} ${'São'.to_upper()} ${'São'.runes().len} ${strings.levenshtein_distance('kitten', 'sitting')}'
}

fn (l &Library) codes() string {
	return '${sha256.hexhash('vcsr')} ${base64.encode_str('vcsr é')} ${urllib.query_escape('a b&c=é')}'
}

fn (l &Library) dates() string {
	day := time.parse('2024-02-28 23:30:00') or { return err.msg() }
	return '${day.add_days(1).ymmdd()} ${day.add(time.hour).weekday_str()} ${day.unix()}'
}

fn (mut l Library) tell() {
	l.now.set(time.utc().format_ss_milli())
	l.waited.set(l.watch.elapsed().milliseconds())
	// a line in three parts, and then one whose last letter is
	last := 'é'
	print('a line in ')
	print('three ')
	print('parts\nand ' + last[..1])
	println(last[1..])
	eprintln('an error')
	C.printf(c'a %slong line\n', 'very '.repeat(30).str) // which C writes in several pieces at once
}

// complain prints what vcsr has its own printf for (see runtime/say.c), and what it has not.
fn (l &Library) complain() {
	eprint('a \0b')
	eprintln('')
	C.fprintf(C.stderr, c'%d', int(-2147483647 - 1))
	C.fprintf(C.stderr, c'%d', 0)
	C.fprintf(C.stderr, c'%s', c' text ')
	C.fprintf(C.stderr, c'%p', voidptr(0x10af))
	C.fprintf(C.stderr, c'%p\n', voidptr(0))
	C.fprintf(C.stderr, c'%5d %x %.2f\n', 42, 255, 1.5)
}

fn (mut l Library) write() {
	l.file.set('')
	os.write_file('/a.txt', 'text') or {
		l.file.set('no file in "${os.getenv('HOME')}": ${err}')
		return
	}
	l.file.set('written')
}

fn (mut l Library) fail() {
	l.now.set('before')
	empty := []int{}
	l.now.set('never ${empty[l.ids.len]}')
}
