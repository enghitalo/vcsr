module main

import os

fn args_error(args []string, known []string) string {
	parse_args(args, known) or { return err.msg() }
	return ''
}

fn test_what_comes_after_a_command() {
	names, flags := parse_args(['app', '--release', '--port', '80'], ['release', 'port N'])!
	assert names == ['app'] && flags == {
		'release': ''
		'port':    '80'
	}
	_, other := parse_args(['--port=80'], ['port N'])!
	assert other == {
		'port': '80'
	}
	for arg in ['--relase', '-release', '--Release', '--', '-'] {
		assert args_error([arg], ['release', 'port N']) == 'there is no ${arg} here: only --release, --port N'
	}
	assert args_error(['--x'], []) == 'there is no --x here: it takes no flags'
	assert args_error(['--release=no'], ['release']) == '--release=no: --release takes no value'
	for args in [['--port'], ['--port='], ['--port', '--release']] {
		assert args_error(args, ['release', 'port N']) == '--port N: what is the N?'
	}
}

fn test_only_a_build_is_served() {
	dir := os.join_path(os.temp_dir(), 'vcsr_cmd_${os.getpid()}')
	defer {
		os.rmdir_all(dir) or {}
	}
	os.mkdir_all('${dir}/dist')!
	os.write_file('${dir}/index.html', 'the page of the app')!
	os.write_file('${dir}/manifest.json', '{"name": "An app that can be installed"}')!
	built(dir) or {
		assert err.msg() == 'there is no build in ${dir} to serve. First: vcsr build ${dir}'
		os.write_file('${dir}/dist/manifest.json', '{"entries": []}')!
		assert built(dir)! == '${dir}/dist'
		assert built('${dir}/dist')! == '${dir}/dist'
		return
	}
	assert false, 'the folder of an app is served'
}
