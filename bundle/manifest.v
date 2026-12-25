module bundle

import os
import crypto.sha256
import encoding.base64
import x.json2
import enghitalo.vanilla.static_assets
import vcsr.router { Route }

// Manifest is dist/manifest.json: what a build says of its files. The page does not read it,
// nor does vanilla. It is for a program that puts the bundle on another server, or that has to
// know the name of a file this time.
pub struct Manifest {
pub:
	spa_fallback string  // the page, which is the answer to an address that is not a file
	routes       []Route // as in app.json
	entries      []Entry
}

// Entry is one of the files.
pub struct Entry {
pub:
	name         string
	content_type string
	immutable    bool   // its name has a hash of what is in it, so a browser can keep it for good
	integrity    string // for the attribute with that name, in HTML
}

// read_manifest reads the manifest of the bundle in the folder `dist`.
pub fn read_manifest(dist string) !Manifest {
	path := os.join_path(dist, 'manifest.json')
	return json2.decode[Manifest](os.read_file(path)!) or { error('${path}: ${err.msg()}') }
}

fn entry(name string, data []u8) Entry {
	return Entry{
		name:         name
		content_type: static_assets.mime_type(name)
		immutable:    name != page_name
		integrity:    'sha256-' + base64.encode(sha256.sum(data))
	}
}
