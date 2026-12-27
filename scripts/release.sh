#!/usr/bin/env bash
# Tag the newest commit of origin/main, and create the GitHub release.
# Run it again when it stops in the middle: it keeps what is already done.
# Usage: scripts/release.sh <version> <file with the release notes>
set -euo pipefail

usage='Usage: scripts/release.sh <version> <file with the release notes>'
version=${1:?$usage}
notes=$(realpath -- "${2:?$usage}")

cd "$(dirname "${BASH_SOURCE[0]}")/.."

# In a temporary directory, aqua reads only the global settings. Use the hk of this repository there.
# Do not use AQUA_CONFIG (see tests/run.sh).
unset AQUA_CONFIG
export AQUA_GLOBAL_CONFIG=$PWD/aqua.yaml

repository=hituzi-no-sippo/hk-config

fail() {
	printf '%s\n' "$*" >&2
	exit 1
}

temp_dir=$(mktemp -d)
trap 'rm -rf "$temp_dir"' EXIT

# Require another repository to read the presets at ref $1, with and without exclusions.
check_presets() {
	local module="hk:/git/github.com/$repository@$1" argument directory
	directory=$temp_dir/$1
	git init --quiet "$directory"
	for argument in 'new {}' 'new { step = List("typos"); group = List("ruby") }'; do
		cat >"$directory/hk.pkl" <<EOF
amends "$module/presets.pkl"

import "$module/helpers.pkl"

steps = helpers.preset($argument)
EOF
		(cd "$directory" && HK_CACHE_DIR=$directory/cache hk validate) ||
			fail "Another repository cannot read the presets at $1 with \`$argument\`."
	done
}

[[ $version =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "$version is not a version such as v0.1.0."
[ -s "$notes" ] || fail "$notes has no release notes."
! grep -qF '<!-- TODO' "$notes" || fail "$notes still has a TODO."

# A tag that is already on GitHub stays, also when main has a new commit.
# Not inside the `if`, where a failure of git would count as no tag.
remote_tag=$(git ls-remote origin "refs/tags/$version")
if [ -z "$remote_tag" ]; then
	git fetch --quiet origin main
	commit=$(git rev-parse FETCH_HEAD)

	conclusion=$(gh api "repos/$repository/commits/$commit/check-runs?check_name=required&filter=latest" \
		--jq '[.check_runs[] | select(.app.slug == "github-actions") | .conclusion] | unique | join(",")')
	[ "$conclusion" = success ] || fail "The check \`required\` has not passed for $commit: ${conclusion:-no result}."

	# hk never reads a tag again, so a broken tag cannot be repaired. Try the commit first.
	check_presets "$commit"

	# --force replaces a local tag that was never pushed, such as one from a run that stopped here.
	git tag --force --annotate --message "$version" "$version" "$commit"
	# Push only the tag. The hook cannot check a branch and a tag in one push.
	git push origin "refs/tags/$version"
fi

check_presets "$version"

if gh release view "$version" --repo "$repository" >/dev/null 2>&1; then
	echo "The release $version exists already."
else
	# Also when the tag is from an earlier run. The list must match the tag, not the newest main.
	git fetch --quiet --tags --force origin
	changes=$(scripts/release-changes.sh "$version" "$version^{commit}")
	printf '%s\n\n%s\n' "$(<"$notes")" "$changes" >"$temp_dir/release-notes.md"
	gh release create "$version" --repo "$repository" --verify-tag --title "$version" --notes-file "$temp_dir/release-notes.md"
fi
