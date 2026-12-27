# Pushes of commits with and without a signature, with the hooks that `hk install` writes.

load test_helper

# Create a remote, and use only the step signed_commits, without the presets. See git-hooks.bats for
# the step in the presets.
setup() {
	create_repo
	cat >hk.pkl <<EOF
$(grep '^amends ' "$ROOT/presets.pkl")

import "$ROOT/steps/signed_commits.pkl" as custom

hooks {
  ["pre-push"] {
    steps {
      ["signed_commits"] = custom.signed_commits
    }
  }
}
EOF
	git init --quiet --bare "$BATS_TEST_TMPDIR/remote.git"
	git remote add origin "$BATS_TEST_TMPDIR/remote.git"
	git add hk.pkl
	git commit --quiet --message 'chore: add hk.pkl'
	hk install
}

# Create a commit without files. $1: the subject. The rest are arguments for git.
commit() {
	local subject=$1
	shift
	git commit --quiet --no-verify --allow-empty --message "$subject" "$@"
}

remote_branches() {
	git ls-remote --heads origin | cut -f 2 | paste -sd ' '
}

# Require a push with the arguments $2... to fail because of the commits with the subjects $1, one on
# each line, and to change nothing in the remote.
expect_unsigned() {
	local subjects=$1 before
	shift
	before=$(git ls-remote origin)
	expect_status 1 git push "$@"
	# hk shows the output of a failed step twice, and before each line the name of the step.
	expect_equal "$(sed -n 's/.*  \([0-9a-f]\{7,\}\) \(.*\)$/\2/p' <<<"$output" | sort -u)" "$subjects"
	expect_equal "$(git ls-remote origin)" "$before"
}

# Run the command that the last `run` showed. $1: what to put in place of `<branch>`.
run_shown_command() {
	local command
	# hk also shows the script of the step, which has the command without the branches.
	command=$(sed -n 's/.*  \(FILTER_BRANCH_SQUELCH_WARNING=1 git .*\)$/\1/p' <<<"$output" | grep -vF 'rev-parse --sq-quote' | sort -u)
	[ -n "$command" ] && bash -c "${command//<branch>/${1-}}"
}

@test "pushes of signed commits succeed" {
	expect_status 0 git push origin main
	git switch --quiet --create topic
	commit 'feat: a'
	expect_status 0 git push origin topic
	git switch --quiet main
	git merge --quiet --no-ff --no-edit topic
	expect_status 0 git push origin main
	expect_equal "$(git rev-parse origin/main)" "$(git rev-parse main)"
}

@test "a push stops at a commit without a signature, until the shown command signs it" {
	local pushed first tree
	git push --quiet origin main
	git switch --quiet --create topic
	commit 'feat: first'
	first=$(git rev-parse HEAD)
	echo a >a.txt
	git add a.txt
	commit 'feat: a' --no-gpg-sign
	commit 'feat: b'
	# An unsigned commit with no files, and a merge of a branch and of the new main.
	git switch --quiet --create side main
	commit 'feat: side' --no-gpg-sign
	git switch --quiet main
	# The remote has a commit without a signature too, such as one of a bot.
	commit 'feat: bot' --no-gpg-sign
	commit 'feat: main'
	git push --quiet --no-verify origin main
	pushed=$(git rev-parse main)
	git switch --quiet topic
	git merge --quiet --no-ff --no-gpg-sign --message 'chore: merge main' main
	git merge --quiet --no-ff --no-gpg-sign --message 'chore: merge side' side
	# A change that only the merge commit has.
	echo b >a.txt
	git commit --quiet --no-verify --amend --all --no-edit --no-gpg-sign
	tree=$(git rev-parse 'topic^{tree}')
	# The command signs the branch without a switch to it.
	git switch --quiet main

	expect_unsigned $'chore: merge main\nchore: merge side\nfeat: a\nfeat: side' origin topic
	run_shown_command
	expect_status 0 git push origin topic
	expect_equal "$(git log --format=%s topic | sort)" "$(printf '%s\n' 'chore: add hk.pkl' \
		'chore: merge main' 'chore: merge side' 'feat: a' 'feat: b' 'feat: bot' 'feat: first' \
		'feat: main' 'feat: side')"
	expect_equal "$(git rev-list --merges --count topic)" 2
	expect_equal "$(git rev-parse 'topic^{tree}')" "$tree"
	# The commits of the remote, and the signed ones before the first that is not, stay as they are.
	git merge-base --is-ancestor "$pushed" topic
	git merge-base --is-ancestor "$first" topic
}

@test "a push stops at a merge commit without a signature" {
	git push --quiet origin main
	git switch --quiet --create topic
	commit 'feat: a'
	git switch --quiet main
	git merge --quiet --no-ff --no-gpg-sign --message 'chore: merge topic' topic
	expect_unsigned 'chore: merge topic' origin main
}

@test "the first push checks every commit, and the shown command signs the first one" {
	git commit --quiet --amend --no-edit --no-gpg-sign
	commit 'feat: a'
	expect_unsigned 'chore: add hk.pkl' origin main
	run_shown_command
	expect_status 0 git push origin main
}

# hk starts the range of a new branch at the local main when the repository has no origin/HEAD.
@test "a push finds a commit that the local main has but the remote does not" {
	git push --quiet origin main
	expect_status 128 git rev-parse --verify refs/remotes/origin/HEAD
	commit 'feat: a' --no-gpg-sign
	git switch --quiet --create topic
	commit 'feat: b'
	expect_unsigned 'feat: a' origin topic
}

@test "a push of several branches checks each of them, and no other branch" {
	git push --quiet origin main
	git switch --quiet --create signed
	commit 'feat: a'
	git switch --quiet --create unsigned
	commit 'feat: b' --no-gpg-sign
	git switch --quiet --create other main
	commit 'feat: c' --no-gpg-sign
	expect_unsigned 'feat: b' origin signed unsigned
	expect_output 'commits of refs/heads/unsigned have'
	expect_unsigned 'feat: b' origin unsigned signed
	expect_unsigned $'feat: b\nfeat: c' origin --all
	expect_status 0 git push origin main signed
	expect_equal "$(remote_branches)" 'refs/heads/main refs/heads/signed'
}

@test "the shown command keeps a branch on top of another one" {
	git push --quiet origin main
	git switch --quiet --create lower
	commit 'feat: a' --no-gpg-sign
	# A shell must not expand the name of the branch.
	# shellcheck disable=SC2016
	git switch --quiet --create 'upper;touch${IFS}pwned'
	commit 'feat: b'
	expect_unsigned 'feat: a' origin --all
	run_shown_command
	git merge-base --is-ancestor lower HEAD
	[ ! -e pwned ]
	expect_status 0 git push origin --all
}

@test "a push that deletes a branch succeeds, and still checks the other branches" {
	git push --quiet origin main main:old main:older
	commit 'feat: a' --no-gpg-sign
	expect_status 0 git push origin --delete old
	expect_equal "$(remote_branches)" 'refs/heads/main refs/heads/older'
	expect_unsigned 'feat: a' origin :older main
}

@test "a push of a tag checks its commits" {
	git push --quiet origin main
	commit 'feat: a' --no-gpg-sign
	git tag --annotate v1 --message v1
	expect_unsigned 'feat: a' origin v1
	run_shown_command main
	git tag --annotate --force v1 --message v1
	expect_status 0 git push origin v1
}

@test "only a header counts as a signature" {
	git push --quiet origin main
	commit $'feat: a\n\ngpgsig -----BEGIN SSH SIGNATURE-----' --no-gpg-sign
	expect_unsigned 'feat: a' origin main
	run_shown_command
	expect_status 0 git push origin main
}

@test "a push of nothing succeeds, whatever the current branch has" {
	git push --quiet origin main
	git switch --quiet --create topic
	commit 'feat: a' --no-gpg-sign
	expect_status 0 git push origin main
}

@test "a run without a push checks its range, and passes when the remote has the commits" {
	git push --quiet origin main
	commit 'feat: a' --no-gpg-sign
	expect_status 1 hk run pre-push --from-ref origin/main --to-ref HEAD
	expect_status 1 hk run pre-push </dev/null
	expect_status 1 hk run pre-push origin --from-ref origin/main --to-ref HEAD
	git push --quiet --no-verify origin main
	expect_status 0 hk run pre-push --from-ref HEAD~1 --to-ref HEAD
}

@test "the step fails in a hook without a push" {
	sed -i 's/pre-push/check/' hk.pkl
	expect_status 1 hk check --all
	expect_output 'Run this step only in the pre-push hook.'
}
