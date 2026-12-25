// Types of another module: the generated code imports only the vcsr runtime, so it
// cannot name them.
module store

import vcsr { Signal, signal }

pub struct Post {
pub:
	id       int
	title    string
	attrs    map[string]string
	tags     []string
	comments []Comment
	stars    &Signal[int] = signal(0)
}

pub struct Comment {
pub:
	by    string
	likes []int
}

pub fn posts() []Post {
	return [
		Post{
			id:       1
			title:    'Hello'
			attrs:    {
				'lang': 'en'
			}
			tags:     ['new', 'top']
			comments: [
				Comment{
					by:    'ann'
					likes: [3, 1]
				},
				Comment{
					by: 'ben'
				},
			]
		},
		Post{
			id:       2
			title:    'Again'
			attrs:    {
				'lang': 'pt'
			}
			tags:     ['old']
			comments: [
				Comment{
					by:    'cid'
					likes: [2]
				},
			]
		},
	]
}
