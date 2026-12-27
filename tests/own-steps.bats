# The steps of `steps/` in another repository: without the presets, and added to them.

load test_helper

setup() {
	create_repo
	printf '#!/bin/sh\nx=1\nif [ "$x" == 1 ]; then\necho y\nfi\n' >a.sh
}

# Both steps take a script without an extension, and leave out bats files, which shuck cannot read.
expect_shuck_files() {
	cp "$1" script
	printf '#!/usr/bin/env bash\n@test "a" {\n\ttrue\n}\n' >a.bats
	local step
	for step in shuck shuck_format; do
		expect_status 1 hk check --step "$step" script
		expect_status 0 hk check --step "$step" a.bats
	done
}

# Lint and format a.sh, which has something to fix for each step.
expect_shuck_works() {
	expect_status 1 hk check --all --step shuck
	expect_output X002
	expect_status 1 hk check --all --step shuck_format
	expect_status 0 hk fix --all --step shuck --step shuck_format
	expect_equal "$(cat a.sh)" $'#!/bin/sh\nx=1\nif [ "$x" = 1 ]; then\n\techo y\nfi'
	expect_status 0 hk check --all --step shuck --step shuck_format
}

@test "shuck works without the presets" {
	# The same version of hk's package as in the presets, or the step fails the type check.
	cat >hk.pkl <<EOF
$(grep '^amends ' "$ROOT/presets.pkl")

import "$ROOT/steps/shuck.pkl" as custom

steps {
  ["shuck"] = custom.shuck
  ["shuck_format"] = custom.shuck_format
}
EOF
	cp a.sh "$BATS_TEST_TMPDIR/bad"
	expect_shuck_works
	expect_shuck_files "$BATS_TEST_TMPDIR/bad"
}

@test "shuck works next to the steps of the presets" {
	cat >hk.pkl <<EOF
amends "$ROOT/presets.pkl"

import "$ROOT/helpers.pkl"
import "$ROOT/steps/shuck.pkl" as custom

steps = (helpers.preset(new {})) {
  ["shuck"] = custom.shuck
  ["shuck_format"] = custom.shuck_format
}
EOF
	expect_shuck_works
}
