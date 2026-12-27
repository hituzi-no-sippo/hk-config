# The step that this repository adds in its own hk.pkl.

load test_helper

setup() {
	create_repo
	git -C "$ROOT" ls-files -z --cached --others --exclude-standard |
		tar --create --directory "$ROOT" --null --files-from - |
		tar --extract
	git add .
}

@test "enabled_steps accepts the committed list" {
	expect_status 0 hk check --all --step enabled_steps
}

@test "enabled_steps fails on an old list, and fix writes the new one" {
	local current
	current=$(cat enabled-steps.txt)
	sed -i '/^typos/d' enabled-steps.txt
	expect_status 1 hk check --all --step enabled_steps
	expect_output '+typos'
	expect_status 0 hk fix --all --step enabled_steps
	expect_equal "$(cat enabled-steps.txt)" "$current"
}
