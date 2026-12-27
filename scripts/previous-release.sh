#!/usr/bin/env bash
# Print the tag of the newest GitHub release other than <version>, or nothing before the first release.
# A tag alone does not count: its push or its release can have failed.
# Usage: scripts/previous-release.sh <version>
set -euo pipefail

version=${1:?Usage: scripts/previous-release.sh <version>}

# The version can be the newest release, for a draft that is made after it.
gh release list --repo hituzi-no-sippo/hk-config --exclude-drafts --limit 2 --json tagName \
	--jq "[.[].tagName | select(. != \"$version\")] | first // empty"
