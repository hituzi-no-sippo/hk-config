#!/usr/bin/env bash
# Print a draft of the release notes: what changed in origin/main since the last release.
# Usage: scripts/release-notes.sh <version>
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

version=${1:?Usage: scripts/release-notes.sh <version>}

# --force replaces a local tag that differs from the one on GitHub.
git fetch --quiet --tags --force origin main
commit=$(git rev-parse FETCH_HEAD)
previous=$(scripts/previous-release.sh "$version")

# Print the names of the steps in `enabled-steps.txt` of commit $1, or nothing without a commit.
steps() {
	[ -n "$1" ] || return 0
	git show "$1:enabled-steps.txt" | sed -nE 's/^([a-z][a-z0-9_]*)( \[!\])?$/\1/p' | sort
}

# Print the names of the packages in `imports/` of commit $1, without the versions, or nothing without a commit.
packages() {
	[ -n "$1" ] || return 0
	git grep -h -E '^ +- name: ' "$1" -- imports | sed -E 's/^ +- name: ([^@]+)@.*/\1/' | sort
}

# Print the lines of stdin as a list, or that there are none.
list() {
	local lines
	# shellcheck disable=SC2016 # Markdown's backticks
	lines=$(sed -E 's/.*/- `&`/')
	printf '%s\n' "${lines:-None.}"
}

hk_package=$(git show "$commit:presets.pkl" | sed -nE 's/^amends "(.*)"$/\1/p')

added=$(comm -13 <(steps "$previous") <(steps "$commit"))
removed=$(comm -23 <(steps "$previous") <(steps "$commit"))
new_packages=$(comm -13 <(packages "$previous") <(packages "$commit"))
changes=$(scripts/release-changes.sh "$version" "$commit")

cat <<EOF
<!-- TODO: say what a repository that uses the presets must change, and remove this comment.
The task \`release\` adds the merged pull requests at the end. Now they are:

${changes:-None.}
-->

## Added steps

$(printf '%s' "$added" | list)

## Removed steps

$(printf '%s' "$removed" | list)

## New tools

EOF
if [ -n "$new_packages" ]; then
	cat <<EOF
<!-- TODO: remove the tools that only hk-config needs. The comments in imports/ name them. -->

\`\`\`yaml
packages:
EOF
	while IFS= read -r package; do
		git grep -h -F -- "- name: $package@" "$commit" -- imports
	done <<<"$new_packages"
	echo '```'
else
	echo None.
fi

cat <<EOF

## Use one step without the presets

A \`hk.pkl\` that reads a file in \`steps/\` must amend this package of hk:

\`\`\`pkl
amends "$hk_package"
\`\`\`
EOF
