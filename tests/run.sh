#!/usr/bin/env bash
# Test the presets: each step, the plan of each hook, and commits and pushes with git.
# Every part runs even when one before it fails.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

# The tests run in temporary directories, where aqua and mise do not find this repository's settings.
# Do not use AQUA_CONFIG: aqua reads it before the `aqua.yaml` of a test's own repository.
unset AQUA_CONFIG
export AQUA_GLOBAL_CONFIG=$PWD/aqua.yaml
mise_tools=$(mise ls --local --json | jq -r 'keys[]')
mise_paths=
while IFS= read -r tool; do
	# mise only warns about a missing tool, and then another version could run.
	path=$(mise bin-paths "$tool")
	if [ -z "$path" ]; then
		echo "$tool is not installed. Run: mise install" >&2
		exit 1
	fi
	mise_paths+=$path:
done <<<"$mise_tools"
# aqua also has an oxfmt, which must not come first (see AGENTS.md).
aqua_root=$(aqua root-dir)
export PATH="$mise_paths$aqua_root/bin:$PATH"

temp_dir=$(mktemp -d)
trap 'rm -rf "$temp_dir"' EXIT

# In GitHub Actions, hk also writes to the summary of the job. Keep the hk of the tests out of it.
unset GITHUB_ACTIONS GITHUB_STEP_SUMMARY

# hk caches the settings by the path of hk.pkl, and each test has its own path.
export HK_CACHE_DIR=$temp_dir/hk

# Without a Ruby, rv installs the newest one, which can be JRuby, and that cannot build rubocop.
# renovate: datasource=ruby-version depName=ruby
ruby=3.4.13
# renovate: datasource=rubygems depName=rubocop
rubocop=rubocop@1.93.0
rv ruby install --quiet "$ruby"
rv tool install --quiet "$rubocop"
# The rubocop that rv writes finds its gems only through `rv tool run`.
# Run directly, it uses the rubocop of the Ruby in PATH.
mkdir "$temp_dir/bin"
printf '#!/bin/sh\nexec rv tool run --no-install --from %s rubocop "$@"\n' "$rubocop" >"$temp_dir/bin/rubocop"
chmod +x "$temp_dir/bin/rubocop"
export PATH="$temp_dir/bin:$PATH"

# `hk test` succeeds when it finds no test, so compare its list with the expected one first.
check_test_list() {
	local expected actual
	expected=$(pkl eval tests/expected-tests.pkl) || return 1
	actual=$(HK_FILE=hk-test.pkl hk test --list) || return 1
	if [ -z "$expected" ]; then
		echo 'tests/expected-tests.pkl expects no test' >&2
		return 1
	fi
	diff -u --label expected --label 'hk test --list' \
		<(sort <<<"$expected") <(sed '/^total: /d' <<<"$actual" | sort)
}

# Run the `.bats` files at the same time, because one after the other takes minutes.
run_bats() {
	local file log pids=() status=0 i=0
	for file in tests/*.bats; do
		bats "$file" >"$temp_dir/${file##*/}.log" 2>&1 &
		pids+=($!)
	done
	for file in tests/*.bats; do
		log=$temp_dir/${file##*/}.log
		wait "${pids[i]}" || status=1
		i=$((i + 1))
		printf -- '-- %s --\n' "$file"
		cat "$log"
	done
	return "$status"
}

failed=()
run() {
	local name=$1
	shift
	printf '== %s ==\n' "$name"
	"$@" || failed+=("$name")
}

run 'list of the step tests' check_test_list
run 'step tests' env HK_FILE=hk-test.pkl hk test
run 'hook tests' run_bats

if [ ${#failed[@]} -gt 0 ]; then
	printf 'Failed: %s\n' "${failed[@]}" >&2
	exit 1
fi
