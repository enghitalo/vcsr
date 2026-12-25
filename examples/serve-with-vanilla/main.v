// A server of your own for an app that `vcsr build` wrote, with vanilla:
//
//	vcsr build examples/counter --release
//	v run examples/serve-with-vanilla examples/counter/dist
module main

import os
import enghitalo.vanilla.core
import enghitalo.vanilla.http1_1.response
import enghitalo.vanilla.server
import enghitalo.vanilla.static_assets

fn main() {
	dist := os.args[1] or {
		eprintln('which dist/ to serve? Try examples/counter/dist, once `vcsr build examples/counter --release` made it')
		exit(1)
	}
	// Read once, here: it has the answer for each file ready, and does not change, so every
	// thread of the server can use it.
	files := static_assets.new(root: dist)!
	mut backend := server.IOBackend.epoll
	$if darwin {
		backend = server.IOBackend.kqueue
	}
	mut srv := server.new_server(
		port:            3000
		io_multiplexing: backend
		handler:         fn [files] (req []u8, mut out []u8, _client_fd int, _worker_state voidptr, mut _event_loop core.EventLoop) core.Step {
			// your own routes go here, before the files
			files.respond_into(req, mut out) or {
				out << response.tiny_bad_request_response
				return .close
			}
			return .done
		}
	)!
	println('serving ${dist} on http://localhost:3000  (Ctrl-C to stop)')
	srv.run()
}
