# `scripts/release.sh` and `scripts/release-notes.sh`, with a local remote and a fake `gh`.

load test_helper

setup() {
	create_repo
	SOURCE="$BATS_TEST_TMPDIR/source"
	REMOTE="$BATS_TEST_TMPDIR/remote.git"
	# hk reads `hk:/git/github.com/...` from this repository too.
	git config --global "url.file://$REMOTE.insteadOf" https://github.com/hituzi-no-sippo/hk-config
	git init --quiet --bare "$REMOTE"
	git init --quiet "$SOURCE"
	cd "$SOURCE" || return 1
	cp -R "$ROOT"/{*.pkl,enabled-steps.txt,aqua.yaml,aqua-checksums.json,Taskfile.yml,cliff.toml,groups,steps,imports,scripts} .
	git add .
	git commit --quiet --message 'feat: add the presets'
	git remote add origin https://github.com/hituzi-no-sippo/hk-config
	git push --quiet origin main
	echo 'The first release. The word TODO alone is fine.' >"$BATS_TEST_TMPDIR/notes.md"

	# Outside a repository, `tests/run.sh` lets aqua find the tools of hk-config. A user has other global
	# settings there, so the script must choose the tools itself.
	echo 'packages: []' >"$BATS_TEST_TMPDIR/aqua.yaml"
	export AQUA_GLOBAL_CONFIG="$BATS_TEST_TMPDIR/aqua.yaml"

	export GH_LOG="$BATS_TEST_TMPDIR/gh.log" GH_CONCLUSION=success
	: >"$GH_LOG.releases"
	mkdir "$BATS_TEST_TMPDIR/bin"
	cat >"$BATS_TEST_TMPDIR/bin/gh" <<'EOF'
#!/bin/sh
echo "$*" >>"$GH_LOG"
case "$1 $2" in
'release view') grep -qx "$3" "$GH_LOG.releases" ;;
'release create')
	for file; do :; done
	cp "$file" "$GH_LOG.notes"
	[ "${GH_CREATE_STATUS:-0}" -eq 0 ] || exit "$GH_CREATE_STATUS"
	echo "$3" >>"$GH_LOG.releases"
	;;
'release list')
	for jq; do :; done
	tac "$GH_LOG.releases" | head -n 2 | jq -R '{tagName: .}' | jq -s . | jq -r "$jq"
	;;
api*) echo "$GH_CONCLUSION" ;;
esac
EOF
	chmod +x "$BATS_TEST_TMPDIR/bin/gh"
	export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

release() {
	scripts/release.sh "${1:-v0.1.0}" "$BATS_TEST_TMPDIR/notes.md"
}

# Merge a pull request with the title $1 on main, as GitHub does.
merge_pull_request() {
	git switch --quiet --create topic
	git commit --quiet --allow-empty --message 'feat: a commit inside the pull request'
	git switch --quiet main
	git merge --quiet --no-ff --message "Merge pull request #7 from hituzi-no-sippo/topic

$1" topic
	git branch --quiet --delete topic
	git push --quiet origin main
}

# Require the remote to have no tag.
expect_no_tag() {
	expect_equal "$(git ls-remote --tags origin)" ''
}

@test "a release tags main and creates the GitHub release" {
	expect_status 0 release
	expect_equal "$(git ls-remote origin 'refs/tags/v0.1.0^{}' | cut -f1)" "$(git rev-parse main)"
	expect_equal "$(grep -c '^release create v0.1.0 .*--verify-tag' "$GH_LOG")" 1
}

@test "a release that stopped after the tag can run again" {
	GH_CREATE_STATUS=1 expect_status 1 release
	local tagged
	tagged=$(git rev-parse main)
	git commit --quiet --allow-empty --message 'chore: change main'
	git push --quiet origin main
	expect_status 0 release
	expect_equal "$(git ls-remote origin 'refs/tags/v0.1.0^{}' | cut -f1)" "$tagged"
	expect_status 0 release
	expect_output 'exists already'
}

@test "a local tag that was never pushed is replaced" {
	git tag --no-sign v0.1.0
	git commit --quiet --allow-empty --message 'chore: change main'
	git push --quiet origin main
	expect_status 0 release
	expect_equal "$(git ls-remote origin 'refs/tags/v0.1.0^{}' | cut -f1)" "$(git rev-parse main)"
}

@test "a release stops when it cannot ask for the tags" {
	cat >"$BATS_TEST_TMPDIR/bin/git" <<EOF
#!/bin/sh
[ "\$1" != ls-remote ] || exit 128
exec $(command -v git) "\$@"
EOF
	chmod +x "$BATS_TEST_TMPDIR/bin/git"
	expect_status 128 release
	rm "$BATS_TEST_TMPDIR/bin/git"
	expect_equal "$(git tag)" ''
	expect_no_tag
}

@test "the task takes notes relative to the current directory" {
	mkdir sub
	cp "$BATS_TEST_TMPDIR/notes.md" sub/draft.md
	cd sub
	expect_status 0 go-task release VERSION=v0.1.0 NOTES=draft.md
	expect_equal "$(head -n 1 "$GH_LOG.notes")" "$(head -n 1 draft.md)"
}

@test "nothing is tagged when the CI has not passed" {
	GH_CONCLUSION=failure expect_status 1 release
	expect_output 'has not passed'
	GH_CONCLUSION='' expect_status 1 release
	expect_output 'no result'
	expect_no_tag
}

@test "nothing is tagged when another repository cannot read the presets" {
	echo 'broken' >>helpers.pkl
	git commit --quiet --all --message 'feat: break the presets'
	git push --quiet origin main
	expect_status 1 release
	expect_output 'cannot read the presets'
	expect_no_tag
}

@test "nothing is tagged with a wrong version or unfinished notes" {
	expect_status 1 release 0.1.0
	expect_output 'is not a version'
	echo '<!-- TODO: write -->' >"$BATS_TEST_TMPDIR/notes.md"
	expect_status 1 release
	expect_output 'still has a TODO'
	: >"$BATS_TEST_TMPDIR/notes.md"
	expect_status 1 release
	expect_output 'has no release notes'
	expect_no_tag
}

@test "the notes show the changes since the last release" {
	expect_status 0 scripts/release-notes.sh v0.1.0
	expect_output '- name: jdx/hk@'
	expect_output 'The comments in imports/ name them.'
	expect_output $'- `typos`\n'
	expect_status 0 release
	# The draft uses the tag on GitHub, not a local one that differs.
	git tag --force --annotate --message wrong v0.1.0 "$(git commit-tree -m wrong 'HEAD^{tree}')"
	sed -i '/^typos/,/^  run/d' enabled-steps.txt
	printf 'new_step [!]\n  files: glob **/*\n' >>enabled-steps.txt
	printf -- '---\npackages:\n  - name: example/new-tool@v1.0.0\n' >imports/typst.yaml
	git add .
	git commit --quiet --message 'feat: change the steps'
	git push --quiet origin main
	expect_status 0 scripts/release-notes.sh v0.2.0
	expect_output $'## Added steps\n\n- `new_step`\n\n## Removed steps\n\n- `typos`\n'
	expect_output $'packages:\n  - name: example/new-tool@v1.0.0\n```'
}

@test "the release lists the merged pull requests by their titles" {
	merge_pull_request 'feat: come before the first release'
	expect_status 0 release
	expect_equal "$(cat "$GH_LOG.notes")" "$(cat "$BATS_TEST_TMPDIR/notes.md")"
	merge_pull_request 'fix: repair a step'
	merge_pull_request 'refactor!: rename a helper'
	merge_pull_request 'feat(groups): add a step'
	merge_pull_request 'ci: change a job'
	merge_pull_request 'revert: add a step'
	merge_pull_request 'Revert "feat: add a step"'
	merge_pull_request 'Change something'
	merge_pull_request 'circular imports are gone'
	git commit --quiet --allow-empty --message 'feat: a commit without a pull request'
	git push --quiet origin main
	local changes='## Changes

### Breaking changes

- rename a helper (#7)

### Features

- groups: add a step (#7)

### Fixes

- repair a step (#7)

### Reverts

- add a step (#7)
- Revert "feat: add a step" (#7)

### Other

- Change something (#7)
- circular imports are gone (#7)'
	# A tag without a release does not start a new list.
	git tag --annotate --message v0.1.1 v0.1.1 HEAD~2
	expect_status 0 scripts/release-notes.sh v0.2.0
	expect_output "$changes"
	GH_CREATE_STATUS=1 expect_status 1 release v0.2.0
	# A pull request that is merged after the tag belongs to the next release.
	merge_pull_request 'feat: come after the tag'
	git tag --delete v0.2.0
	expect_status 0 release v0.2.0
	expect_equal "$(cat "$GH_LOG.notes")" "$(cat "$BATS_TEST_TMPDIR/notes.md")

$changes"
	# The list of a version stays the same after its release.
	expect_status 0 scripts/release-changes.sh v0.2.0 v0.2.0
	expect_output "$changes"
}
