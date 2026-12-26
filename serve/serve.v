// The server of `vcsr serve`, for development: it gives a bundle to the browser with vanilla,
// and after a new build the new one, with no restart.
module serve

import net
import os
import sync
import enghitalo.vanilla.core
import enghitalo.vanilla.http1_1.response
import enghitalo.vanilla.server
import enghitalo.vanilla.static_assets

// Site is the bundle in the folder `dist`.
pub struct Site {
	dist string
mut:
	lock   sync.RwMutex
	assets &static_assets.AssetServer = unsafe { nil }
	page   string // the index.html that `assets` has
}

// site reads the bundle in the folder `dist`: what `vcsr build` wrote, or any other files.
pub fn site(dist string) !&Site {
	mut s := &Site{
		dist: dist
	}
	s.lock.init()
	s.load(s.read_page())!
	return s
}

// respond adds the answer to the request `req` to `out`.
pub fn (mut s Site) respond(req []u8, mut out []u8) ! {
	s.current().respond_into(req, mut out)!
}

// current is the bundle as the last build left it. The page is the last file that one wrote
// (see bundle.build), and has the names of the others, which `assets` may not know.
fn (mut s Site) current() &static_assets.AssetServer {
	now := s.read_page()
	s.lock.rlock()
	assets, is_same := s.assets, now == s.page
	s.lock.runlock()
	if is_same {
		return assets
	}
	s.lock.lock()
	defer {
		s.lock.unlock()
	}
	s.load(now) or { eprintln('vcsr: ${err.msg()}, so what was there is still served') }
	return s.assets
}

// load reads the files. Those of the build before stay in memory, for a request may be
// sending one.
fn (mut s Site) load(page string) ! {
	assets := static_assets.new(root: s.dist)!
	s.assets = &assets
	s.page = page
}

// read_page is the page as it is there now, or '' in a folder that has none.
fn (s &Site) read_page() string {
	return os.read_file(os.join_path(s.dist, 'index.html')) or { '' }
}

// run serves the bundle in the folder `dist` until the program ends.
pub fn run(dist string, port int) ! {
	// vanilla would share the port with another server that does the same, as a `vcsr serve` of
	// another app does, and each would get some of the requests
	mut alone := net.listen_tcp(.ip, '0.0.0.0:${port}') or {
		return error('port ${port} is not free (${err.msg()}): say another one with --port')
	}
	alone.close()!
	mut s := site(dist)!
	mut backend := server.IOBackend.epoll
	$if darwin {
		backend = server.IOBackend.kqueue
	}
	mut srv := server.new_server(
		port:            port
		io_multiplexing: backend
		handler:         fn [mut s] (req []u8, mut out []u8, _client_fd int, _worker_state voidptr, mut _event_loop core.EventLoop) core.Step {
			s.respond(req, mut out) or {
				out << response.tiny_bad_request_response
				return .close
			}
			return .done
		}
	)!
	println('vcsr: serving ${dist} on http://localhost:${port}, and to the network  (Ctrl-C to stop)')
	srv.run()
}
