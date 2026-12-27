# shellcheck shell=bash

# The root of hk-config.
ROOT=$(realpath "$BATS_TEST_DIRNAME/..")

# Create a git repository that uses the presets, and enter it.
# $1: the argument of `helpers.preset`, such as `new { step = List("typos") }`.
create_repo() {
	# Ignore the user's git settings, such as signing and `core.hooksPath`.
	# hk and cog also read the git settings in XDG_CONFIG_HOME, even when GIT_CONFIG_GLOBAL is set.
	# cog 7.0.0 crashes without a `user.name` and a `user.email`, so keep both at the same file.
	# https://github.com/cocogitto/cocogitto/issues/577
	export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/config"
	export GIT_CONFIG_GLOBAL="$XDG_CONFIG_HOME/git/config" GIT_CONFIG_NOSYSTEM=1
	mkdir -p "$XDG_CONFIG_HOME/git"
	unset MISE_CONFIG_DIR
	git config --global user.name test
	git config --global user.email test@example.com
	git config --global init.defaultBranch main
	# Sign the commits, because the step signed_commits stops a push of commits without a signature.
	# Like GPG, and unlike Ed25519, an ECDSA key gives another signature each time, so the tests notice when
	# something signs a commit again.
	ssh-keygen -q -t ecdsa -N '' -f "$XDG_CONFIG_HOME/key" <<<y >/dev/null
	git config --global gpg.format ssh
	git config --global user.signingKey "$XDG_CONFIG_HOME/key"
	git config --global commit.gpgSign true
	# Do not let the environment of a hook or of CI point git and hk at another repository.
	unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE HK_FILE

	REPO="$(realpath "$BATS_TEST_TMPDIR")/repo"
	git init --quiet "$REPO"
	cd "$REPO" || return 1
	cat >hk.pkl <<EOF
amends "$ROOT/presets.pkl"

import "$ROOT/helpers.pkl"

steps = helpers.preset(${1:-new {\}})
EOF
}

# Run a command and require the exit status $1. Print the output when it differs.
# shellcheck disable=SC2154 # bats' run sets $status and $output
expect_status() {
	local expected=$1
	shift
	run "$@"
	if [ "$status" -ne "$expected" ]; then
		printf 'command: %s\nexpected status: %s\nactual status: %s\noutput:\n%s\n' \
			"$*" "$expected" "$status" "$output" >&2
		return 1
	fi
}

# Require $1 to equal $2, and print the difference.
expect_equal() {
	diff -u --label expected --label actual <(printf '%s\n' "$2") <(printf '%s\n' "$1") >&2
}

# Require the output of the last `run` to contain $1.
# shellcheck disable=SC2154 # bats' run sets $output
expect_output() {
	if [[ $output != *"$1"* ]]; then
		printf 'expected in the output: %s\noutput:\n%s\n' "$1" "$output" >&2
		return 1
	fi
}

# Require $1 not to be in the output of the last `run`, nor in the logs that hk writes in .git.
# Do not print the output, because it has $1.
expect_hidden() {
	if [[ $output == *"$1"* ]]; then
		echo "the output has a text that it must not have: ${1:0:8}..." >&2
		return 1
	fi
	[ -s .git/hk/output.log ] || {
		echo 'hk wrote no log' >&2
		return 1
	}
	if grep -rqF -- "$1" .git/hk; then
		echo "a log in .git/hk has a text that it must not have: ${1:0:8}..." >&2
		return 1
	fi
}

# The steps that hook $1 runs, one on each line. The rest are arguments for hk.
planned_steps() {
	local hook=$1
	shift
	local plan
	# `pre-push` reads the pushed refs from stdin.
	plan=$(hk "$hook" "$@" --plan --json </dev/null) || {
		echo "hk $hook failed"
		return 1
	}
	jq -r '.steps[] | select(.status == "included") | .name' <<<"$plan" | sort
}

# Create a remote that has main, and push the branch topic with the hooks.
# $1: the argument of `helpers.preset`.
create_remote() {
	# When these fail, the steps that look for secrets do not run. typos can find a typo in the random
	# key, and pkl_format wants to wrap the imports when the path of this repository is long.
	local exclusions='new { step = List("typos", "pkl_format") }'
	create_repo "${1:-$exclusions}"
	git init --quiet --bare "$BATS_TEST_TMPDIR/remote.git"
	git remote add origin "$BATS_TEST_TMPDIR/remote.git"
	git add .
	git commit --quiet --message 'chore: add hk.pkl'
	git push --quiet origin main
	git remote set-head origin main
	git switch --quiet --create topic
	hk install
}
