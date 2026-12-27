# Which steps each hook runs, and whether the exclusions work.

load test_helper

setup() {
	create_repo
	add_files
}

# One file for each tested language.
add_files() {
	mkdir -p .github/workflows src
	echo 'a = 1' >config.toml
	echo '{}' >aqua-checksums.json
	echo '[tools]' >mise.toml
	echo 'print(1)' >a.py
	echo 'version = 1' >uv.lock
	echo 'FROM scratch' >Dockerfile
	echo 'services: {}' >compose.yaml
	echo '# Title' >README.md
	echo 'a: 1' >config.yaml
	echo 'export const a = 1;' >src/a.ts
	echo '{ "name": "a", "workspaces": [] }' >package.json
	echo 'a { color: red; }' >src/a.css
	echo '{}' >.stylelintrc.json
	printf '#!/bin/sh\necho a\n' >a.sh
	mkdir app
	echo 'puts 1' >app/a.rb
	echo 'name: ci' >.github/workflows/ci.yaml
	git add .
}

# A new commit without files, for a push that adds every file.
empty_commit() {
	git commit-tree -m empty "$(git mktree </dev/null)"
}

# The steps that run in every repository, because it has an hk.pkl.
common_steps() {
	sort <<'EOF'
check_added_large_files
check_case_conflict
check_merge_conflict
check_symlinks
check_portable_filenames
destroyed_symlinks
byte_order_marker
editorconfig_checker
fix_smart_quotes
keep_sorted
mixed_line_ending
newlines
trailing_whitespace
typos
check_vcs_permalinks
lychee
betterleaks
kingfisher
trufflehog
detect_private_key
check_executables_have_shebangs
check_shebang_scripts_are_executable
hk_validate
pkl
pkl_format
EOF
}

# Every step for the files of `add_files`.
all_steps() {
	{
		common_steps
		cat <<'EOF'
ox_lint
oxfmt
knip
sherif
tsc
stylelint
shellcheck
shfmt
brakeman
fasterer
reek
rubocop
sorbet
ruff
ruff_format
ty
uv_lock
osv_scanner
tombi
tombi_format
ryl
ryl_format
ryl_markdown
ryl_markdown_format
rumdl
arbitre
gh_actions_lock
ghalint_workflow
zizmor
mise
hadolint
droast
dclint
EOF
	} | sort
}

# The steps that change files. aqua_update_checksum has no check, so `check` and `pre-push` skip it.
all_fix_steps() {
	{
		all_steps
		echo aqua_update_checksum
	} | sort
}

# The steps that some hooks leave out, and that `helpers.networkSteps` lists.
network_steps() {
	sort <<'EOF'
bundle_audit
cargo_deny
kubeconform
lychee
lychee_extended
osv_scanner
renovate_deps
terraform_validate
vale
EOF
}

# The steps that `pre-commit` leaves out.
skipped_steps() {
	{
		network_steps
		printf '%s\n' kingfisher trufflehog
	} | sort
}

# Use the presets with every step that some hooks leave out, without its condition, and add a file
# for each. `lychee` is not in a group.
add_skipped_steps() {
	local step
	{
		printf 'amends "%s/presets.pkl"\n\nimport "%s/helpers.pkl"\n\n' "$ROOT" "$ROOT"
		echo 'steps = (helpers.preset(new { step = List("lychee") })) {'
		echo '  ["lychee"] = helpers.builtins["lychee"]'
		echo '  [helpers.mainGroup] {'
		echo '    steps {'
		for step in $(skipped_steps | grep -vx lychee); do
			printf '      ["%s"] = helpers.builtins["%s"]\n' "$step" "$step"
		done
		printf '    }\n  }\n}\n'
	} >hk.pkl
	mkdir k8s
	echo 'a: 1' >k8s/a.yaml
	touch Cargo.toml Gemfile.lock main.tf
	git add .
}

# The steps of `planned_steps` that `add_skipped_steps` is for.
planned_skipped_steps() {
	local steps
	steps=$(planned_steps "$@") || return 1
	grep -xF "$(skipped_steps)" <<<"$steps" || true
}

# The steps that run before a commit.
pre_commit_steps() {
	{
		all_fix_steps | grep -vxF "$(skipped_steps)"
		echo no_commit_to_branch
	} | sort
}

# The steps that run before a push.
pre_push_steps() {
	{
		all_steps | grep -vxF "$(network_steps)"
		echo signed_commits
	} | sort
}

# The steps of `all_steps` without those in the arguments.
all_steps_except() {
	all_steps | grep -vxF "$(printf '%s\n' "$@")"
}

@test "check runs every step but those for the commit message" {
	expect_equal "$(planned_steps check --all)" "$(all_steps)"
}

@test "fix runs every step but those for the commit message" {
	expect_equal "$(planned_steps fix --all)" "$(all_fix_steps)"
}

@test "pre-commit runs no_commit_to_branch, but no step that uses the network" {
	expect_equal "$(planned_steps run pre-commit)" "$(pre_commit_steps)"
}

@test "pre-push runs the steps of check that do not use the network" {
	git commit --quiet --no-verify --message 'chore: add files'
	expect_equal "$(planned_steps run pre-push --from-ref "$(empty_commit)" --to-ref HEAD)" "$(pre_push_steps)"
}

@test "check and fix run the steps that use the network and every step for secrets" {
	add_skipped_steps
	expect_equal "$(planned_skipped_steps check --all)" "$(skipped_steps)"
	expect_equal "$(planned_skipped_steps fix --all)" "$(skipped_steps)"
}

@test "pre-commit runs no step that uses the network, and only betterleaks for secrets" {
	add_skipped_steps
	expect_equal "$(planned_skipped_steps run pre-commit)" ''
	expect_equal "$(planned_steps run pre-commit | grep -x betterleaks)" betterleaks
}

@test "pre-push runs no step that uses the network, but every step for secrets" {
	add_skipped_steps
	git commit --quiet --no-verify --message 'chore: add files'
	expect_equal "$(planned_skipped_steps run pre-push --from-ref "$(empty_commit)" --to-ref HEAD)" \
		$'kingfisher\ntrufflehog'
}

# hk warns about a step that depends on a step that the hook does not have.
@test "a step can depend on a step that some hooks leave out" {
	cat >hk.pkl <<EOF
amends "$ROOT/presets.pkl"

import "$ROOT/helpers.pkl"

steps = (helpers.preset(new {})) {
  ["lychee"] = helpers.builtins["lychee"]
  ["without_depends"] {
    check = "true"
  }
  ["after_lychee"] {
    depends = List("lychee", "no_commit_to_branch")
    check = "true"
  }
  [helpers.mainGroup] {
    steps {
      ["trufflehog"] = helpers.builtins["trufflehog"]
      ["after_trufflehog"] {
        depends = "trufflehog"
        check = "true"
      }
    }
  }
}
EOF
	expect_status 0 hk validate --deny-warnings
	expect_equal "$(planned_steps run pre-commit | grep -x "after_.*\|without_depends")" \
		$'after_lychee\nafter_trufflehog\nwithout_depends'
}

# hk reads an entry without `new Config.Group` or `new Config.Step` as a `Dynamic`.
@test "the hooks leave out steps of a group that the user adds" {
	local group
	for group in '' '= new Config.Group'; do
		cat >hk.pkl <<EOF
amends "$ROOT/presets.pkl"

import "package://github.com/jdx/hk/releases/download/v2.19.0/hk@2.19.0#/Config.pkl"

import "$ROOT/helpers.pkl"

steps = (helpers.preset(new { step = List("kingfisher") })) {
  ["own_group"] $group {
    steps {
      ["kingfisher"] = helpers.builtins["kingfisher"]
      ["own_step"] {
        check = "true"
      }
      ["after_kingfisher"] {
        depends = List("kingfisher")
        check = "true"
      }
    }
  }
}
EOF
		expect_status 0 hk validate --deny-warnings
		expect_equal "$(planned_steps run pre-commit | grep 'own_step\|kingfisher')" \
			$'after_kingfisher\nown_step'
		expect_equal "$(planned_steps check --all | grep 'own_step\|kingfisher')" \
			$'after_kingfisher\nkingfisher\nown_step'
	done
}

@test "a hook that the presets do not have can run the steps of check" {
	cat >>hk.pkl <<'EOF'

hooks {
  ["post-merge"] {
    steps = helpers.hookSteps("post-merge", module.steps)
  }
}
EOF
	expect_equal "$(planned_steps run post-merge 0 --all)" "$(all_steps)"
}

# Without the effect of a command, hk refuses to run its step.
@test "pre-commit can run with --safe" {
	expect_status 0 hk run pre-commit --safe --step no_commit_to_branch --plan
	git switch --quiet --create topic
	expect_status 0 hk run pre-commit --safe --step no_commit_to_branch
}

@test "commit-msg runs only the steps for the commit message" {
	echo 'feat: a' >message
	expect_equal "$(planned_steps run commit-msg message)" cocogitto_commit_msg
	echo hk >.harper-dictionary.txt
	expect_equal "$(planned_steps run commit-msg message)" $'cocogitto_commit_msg\nharper_commit_message'
	# The dictionary turns on harper_commit_message in the other hooks too, if they have it.
	git add .
	git commit --quiet --no-verify --message 'chore: add files'
	expect_equal "$(planned_steps check --all | grep commit_m)" ''
	expect_equal "$(planned_steps fix --all | grep commit_m)" ''
	expect_equal "$(planned_steps run pre-commit --all | grep commit_m)" ''
	expect_equal "$(planned_steps run pre-push --from-ref "$(empty_commit)" --to-ref HEAD | grep commit_m)" ''
}

@test "the git steps run first, then the steps that change any text" {
	local groups
	groups=$(hk check --all --plan --json |
		jq -r '[.steps[] | select(.status == "included")] | group_by(.parallelGroupId)[:2][]
			| map(.name) | sort | join(" ")')
	expect_equal "$groups" "check_added_large_files check_case_conflict check_merge_conflict check_portable_filenames check_symlinks destroyed_symlinks
byte_order_marker editorconfig_checker fix_smart_quotes keep_sorted mixed_line_ending newlines trailing_whitespace typos"
}

@test "steps run only when a file matches" {
	git rm --quiet --cached -r .
	find . -mindepth 1 -maxdepth 1 ! -name .git ! -name hk.pkl -exec rm -r {} +
	git add .
	expect_equal "$(planned_steps check --all)" "$(common_steps)"
}

@test "an excluded step runs in no hook" {
	create_repo 'new { step = List("typos", "cocogitto_commit_msg") }'
	git add .
	expect_equal "$(planned_steps check --all)" "$(all_steps_except typos)"
	expect_equal "$(planned_steps fix --all)" "$(all_fix_steps | grep -vxF typos)"
	expect_equal "$(planned_steps run pre-commit)" "$(pre_commit_steps | grep -vxF typos)"
	git commit --quiet --no-verify --message 'chore: add files'
	expect_equal "$(planned_steps run pre-push --from-ref "$(empty_commit)" --to-ref HEAD)" \
		"$(pre_push_steps | grep -vxF typos)"
	echo 'feat: a' >message
	expect_equal "$(planned_steps run commit-msg message)" ''
}

@test "an excluded group runs in no hook" {
	create_repo 'new { group = List("ruby", "git", "commit-msg") }'
	git add .
	local excluded
	excluded=$(printf '%s\n' brakeman fasterer reek rubocop sorbet check_added_large_files \
		check_case_conflict check_merge_conflict check_portable_filenames check_symlinks \
		destroyed_symlinks no_commit_to_branch signed_commits)
	expect_equal "$(planned_steps check --all)" "$(all_steps | grep -vxF "$excluded")"
	expect_equal "$(planned_steps fix --all)" "$(all_fix_steps | grep -vxF "$excluded")"
	expect_equal "$(planned_steps run pre-commit)" "$(pre_commit_steps | grep -vxF "$excluded")"
	git commit --quiet --no-verify --message 'chore: add files'
	expect_equal "$(planned_steps run pre-push --from-ref "$(empty_commit)" --to-ref HEAD)" \
		"$(pre_push_steps | grep -vxF "$excluded")"
	echo 'feat: a' >message
	expect_equal "$(planned_steps run commit-msg message)" ''
}

# hk warns about a step that depends on a step that the preset does not have.
@test "excluding a step that another one depends on leaves a valid hk.pkl" {
	create_repo 'new { step = List("ruff", "cargo_clippy", "golangci_lint", "deadnix") }'
	git add .
	expect_status 0 hk validate --deny-warnings
	expect_equal "$(planned_steps check --all)" "$(all_steps_except ruff)"
	# ryl_markdown_format depends on a step of another group.
	create_repo 'new { group = List("markdown") }'
	git add .
	expect_status 0 hk validate --deny-warnings
	expect_equal "$(planned_steps check --all)" "$(all_steps_except rumdl)"
}

@test "an unknown name in the exclusions fails" {
	create_repo 'new { step = List("no_such_step") }'
	expect_status 1 hk validate
	expect_output 'no_such_step'
}

# hk reads hk.pkl with its own evaluator, but the pkl step uses the pkl CLI.
@test "the pkl steps accept an hk.pkl with exclusions" {
	create_repo 'new { step = List("typos"); group = List("ruby") }'
	# `pkl format` wraps the imports when the path of this repository is long.
	pkl format --write hk.pkl >/dev/null || true
	git add .
	expect_status 0 hk check --all --step pkl --step pkl_format --step hk_validate
}

# hk itself stops on an invalid hk.pkl. The step is for what hk only warns about.
@test "hk_validate fails on an hk.pkl with a warning" {
	cat >>hk.pkl <<'EOF'

hooks {
  ["pre-push"] {
    steps {
      ["does_nothing"] {}
    }
  }
}
EOF
	expect_status 1 hk check --step hk_validate hk.pkl
	expect_output 'does_nothing'
}
