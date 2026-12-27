# Which steps check the files that `.gitattributes` marks `linguist-generated`.

load test_helper

setup() {
	create_repo
}

@test "the steps do not change a generated file" {
	local file
	for file in a.json b.json; do
		printf '{"a":   1}  ' >"$file"
	done
	cp a.json expected.json
	echo 'a.json linguist-generated' >.gitattributes
	echo 'expected.json linguist-generated' >>.gitattributes
	expect_status 0 hk fix --all --step oxfmt --step trailing_whitespace --step newlines
	expect_equal "$(cat a.json)" "$(cat expected.json)"
	expect_equal "$(cat b.json)" '{ "a": 1 }'
}

@test "a repository can turn skip_generated off" {
	printf '\nskip_generated = false\n' >>hk.pkl
	printf '{"a":   1}' >a.json
	echo 'a.json linguist-generated' >.gitattributes
	expect_status 0 hk fix --all --step oxfmt
	expect_equal "$(cat a.json)" '{ "a": 1 }'
}

@test "these steps run when every file is generated" {
	local file
	mkdir -p .github/workflows .github/actions/a
	for file in .github/workflows/ci.yaml .github/actions/a/action.yaml .github/renovate-tracked-deps.json \
		.harper-dictionary.txt Cargo.toml Gemfile.lock a.go a.ts aqua-checksums.json deny.toml go.sum uv.lock; do
		echo >"$file"
	done
	echo '* linguist-generated' >.gitattributes
	git add .
	local checked='arbitre
bundle_audit
cargo_deny
check_added_large_files
check_case_conflict
check_merge_conflict
check_portable_filenames
check_symlinks
destroyed_symlinks
detect_private_key
gh_actions_lock
ghalint_action
ghalint_workflow
gomod_tidy
osv_scanner
renovate_deps
uv_lock
zizmor'
	expect_equal "$(planned_steps check --all)" "$(printf '%s\n' "$checked" betterleaks kingfisher trufflehog | sort)"
	expect_equal "$(planned_steps fix --all | grep -x aqua_update_checksum)" aqua_update_checksum
}

@test "a commit that has only a generated file cannot go to main" {
	echo '*.gen linguist-generated' >.gitattributes
	create_remote
	git switch --quiet main
	echo a >a.gen
	git add a.gen
	expect_status 1 git commit --message 'feat: add a generated file'
	expect_output "protected branch 'main'"
}

@test "the message of a commit that has only a generated file is checked" {
	echo '*.gen linguist-generated' >.gitattributes
	create_remote
	echo a >a.gen
	git add a.gen
	expect_status 1 git commit --message 'add a generated file'
	expect_output 'cocogitto_commit_msg – ERROR'
	expect_status 0 git commit --message 'feat: add a generated file'
}

@test "harper checks the message of a commit that has only a generated file" {
	echo '*.gen linguist-generated' >.gitattributes
	create_remote
	echo hk >.harper-dictionary.txt
	git add .harper-dictionary.txt
	git commit --quiet --no-verify --message 'chore: add a dictionary'
	echo a >a.gen
	git add a.gen
	expect_status 1 git commit --message 'feat: add an generated file'
	expect_output 'Incorrect indefinite article'
}

@test "a builtin that the presets leave out also checks a commit that has only a generated file" {
	cat >>hk.pkl <<'PKL'

hooks {
  ["commit-msg"] {
    steps {
      ["check_conventional_commit"] = helpers.builtins["check_conventional_commit"]
    }
  }
}
PKL
	echo '*.gen linguist-generated' >.gitattributes
	git add .
	git commit --quiet --message 'chore: add hk.pkl'
	echo a >a.gen
	git add a.gen
	echo 'add a generated file' >"$BATS_TEST_TMPDIR/message"
	expect_status 1 hk run commit-msg "$BATS_TEST_TMPDIR/message" --step check_conventional_commit
	expect_output 'Invalid commit type'
}

@test "a push that has only a generated file is checked for signatures and secrets" {
	local step
	echo '*.gen linguist-generated' >.gitattributes
	create_remote
	echo a >a.gen
	git add a.gen
	git -c commit.gpgSign=false commit --quiet --message 'feat: add a generated file'
	expect_status 1 git push origin topic
	expect_output 'have no signature'
	git reset --quiet --hard main
	openssl genrsa 2048 >a.gen 2>/dev/null
	git add a.gen
	git commit --quiet --no-verify --message 'feat: add a generated file'
	for step in betterleaks kingfisher trufflehog detect_private_key; do
		HK_SKIP_STEPS=$(printf '%s\n' betterleaks kingfisher trufflehog detect_private_key | grep -vx "$step" | paste -sd ,) \
			expect_status 1 git push origin topic
		expect_output "$step – ERROR"
	done
	expect_equal "$(git ls-remote origin refs/heads/topic)" ''
}
