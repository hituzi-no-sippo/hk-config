# Whether the steps run only in the repositories and on the files that they are for.

load test_helper

setup() {
	create_repo
}

# Require that `hk check` runs the step $1 only after the file $3 with the content $4 exists.
# $2: a file that the step checks.
expect_condition() {
	local step=$1 file=$2 config=$3 content=$4
	mkdir -p "$(dirname "$file")" "$(dirname "$config")"
	[ -e "$file" ] || echo >"$file"
	expect_equal "$step without $config: $(step_status "$step")" "$step without $config: skipped"
	printf '%s\n' "$content" >"$config"
	expect_equal "$step with $config: $(step_status "$step")" "$step with $config: included"
	rm "$config"
}

# Whether `hk check` runs the step $1: included or skipped.
# $2: check only this file, not all files.
step_status() {
	hk check "${2:---all}" --plan --json | jq -r --arg step "$1" '.steps[] | select(.name == $step) | .status'
}

@test "stylelint runs only with a configuration" {
	expect_condition stylelint a.css .stylelintrc.json '{}'
	expect_condition stylelint a.css web/stylelint.config.mjs 'export default {};'
	expect_condition stylelint a.css package.json '{ "stylelint": {} }'
	echo '{ "devDependencies": { "stylelint": "18.2.0" } }' >package.json
	expect_equal "$(step_status stylelint)" skipped
}

@test "sherif runs only in a repository with workspaces" {
	expect_condition sherif packages/a/package.json package.json '{ "workspaces": ["packages/*"] }'
	# A word in another place does not count.
	echo '{ "name": "a", "keywords": ["workspaces"] }' >package.json
	expect_condition sherif packages/a/package.json pnpm-workspace.yaml 'packages: [packages/*]'
	# pnpm also reads its settings from this file, and sherif fails when it has only settings.
	echo 'onlyBuiltDependencies: [esbuild]' >pnpm-workspace.yaml
	expect_equal "$(step_status sherif)" skipped
	# sherif needs the package.json at the root.
	rm package.json
	echo 'packages: [packages/*]' >pnpm-workspace.yaml
	expect_equal "$(step_status sherif)" skipped
}

@test "sql_fluff runs only with a configuration" {
	expect_condition sql_fluff a.sql .sqlfluff '[sqlfluff]'
	expect_condition sql_fluff a.sql pyproject.toml '[tool.sqlfluff.core]'
	expect_condition sql_fluff a.sql setup.cfg '[sqlfluff]'
	echo 'dependencies = ["sqlfluff"]' >pyproject.toml
	expect_equal "$(step_status sql_fluff)" skipped
}

@test "cargo_deny runs only with a configuration" {
	expect_condition cargo_deny Cargo.toml deny.toml '[licenses]'
	expect_condition cargo_deny Cargo.toml .deny.toml '[licenses]'
}

@test "gh_actions_lock runs only with a workflow" {
	expect_condition gh_actions_lock .github/actions/a/action.yaml .github/workflows/ci.yml 'name: ci'
	expect_condition gh_actions_lock .github/actions/a/action.yaml .github/workflows/ci.yaml 'name: ci'
}

@test "a condition does not count an ignored file" {
	echo 'a {}' >a.css
	echo '{}' >.stylelintrc.json
	echo .stylelintrc.json >.gitignore
	expect_equal "$(step_status stylelint)" skipped
}

@test "a condition does not depend on the git settings of the user" {
	git config --global submodule.recurse true
	git config --global grep.patternType extended
	expect_condition stylelint a.css package.json '{ "stylelint": {} }'
	expect_condition sql_fluff a.sql pyproject.toml '[tool.sqlfluff.core]'
}

@test "a repository without Ruby does not need rubocop" {
	echo '{ "a": 1 }' >user.schema
	echo 'Name: a' >a.spec
	echo 'brew "git"' >Brewfile
	expect_equal "$(step_status rubocop)" skipped
	echo 'puts 1' >a.rb
	expect_equal "$(step_status rubocop)" included
}

@test "brakeman runs only with a Rails application" {
	expect_condition brakeman a.rb app/models/a.rb 'puts 1'
	mkdir -p packages/web/app
	echo 'puts 1' >packages/web/app/a.rb
	expect_equal "$(step_status brakeman)" skipped
}

@test "the Dockerfile linters leave out documents and ignore files" {
	echo '# Title' >Dockerfile.md
	echo 'node_modules' >Dockerfile.dockerignore
	expect_equal "$(step_status hadolint) $(step_status droast)" 'skipped skipped'
	echo 'FROM scratch' >Dockerfile.dev
	expect_equal "$(step_status hadolint) $(step_status droast)" 'included included'
}

@test "editorconfig_checker accepts and keeps the indents and line breaks of Markdown" {
	printf 'root = true\n[*]\nindent_style = space\nindent_size = 2\ntrim_trailing_whitespace = true\n' >.editorconfig
	printf '1. a\n\n   b  \n   c\n' >a.md
	cp a.md expected.md
	expect_status 0 hk fix --all --step editorconfig_checker
	expect_status 0 hk check --all --step editorconfig_checker
	expect_equal "$(cat a.md)" "$(cat expected.md)"
}

@test "editorconfig_checker accepts the YAML and TOML that the formatters write" {
	printf 'root = true\n[*]\nindent_style = space\nindent_size = 4\n' >.editorconfig
	printf 'a:\n    b:\n        c: 1\n' >a.yaml
	printf 'a = [\n    1,\n    2,\n]\n' >a.toml
	expect_status 0 hk fix --all --step editorconfig_checker --step ryl_format --step tombi_format
	expect_status 0 hk check --all --step editorconfig_checker --step ryl_format --step tombi_format
}

@test "editorconfig_checker leaves out lockfiles" {
	printf 'root = true\n[*]\nindent_style = space\nindent_size = 4\n' >.editorconfig
	printf '{\n  "checksums": []\n}\n' >aqua-checksums.json
	cp aqua-checksums.json bun.lock
	# SwiftPM writes this one.
	cp aqua-checksums.json Package.resolved
	expect_status 0 hk check --all --step editorconfig_checker
	cp aqua-checksums.json a.json
	expect_status 1 hk check --all --step editorconfig_checker
}

@test "check_merge_conflict accepts an underlined heading, but no conflict" {
	printf 'Heading\n=======\n' | tee a.md >a.rst
	expect_status 0 hk check --all --step check_merge_conflict
	printf '<<<<<<< HEAD\na\n=======\nb\n>>>>>>> topic\n' >a.txt
	expect_status 1 hk check --all --step check_merge_conflict
}

@test "mise formats only the files that git does not ignore" {
	printf '[tools]\na="1"\n' | tee mise.toml >mise.local.toml
	echo mise.local.toml >.gitignore
	expect_status 1 hk check --all --step mise
	expect_status 0 hk fix --all --step mise
	expect_status 0 hk check --all --step mise
	expect_equal "$(cat mise.toml)" $'[tools]\na = "1"'
	expect_equal "$(cat mise.local.toml)" $'[tools]\na="1"'
}

@test "harper, vale, and ls_lint run only with a configuration" {
	expect_condition harper a.md .harper-dictionary.txt hk
	expect_condition vale a.md .vale.ini 'StylesPath = styles'
	expect_condition ls_lint a.md .ls-lint.yml 'ls: {}'
}

@test "ryl uses the rules of the presets only without a configuration" {
	# A key such as the `on` of a workflow is fine.
	echo 'on: push' >a.yaml
	expect_status 0 hk check --all --step ryl
	echo 'a: yes' >>a.yaml
	printf -- '---\na: yes\n---\n\n# Title\n' >a.md
	expect_status 1 hk check --all --step ryl
	expect_output '2:4'
	expect_status 1 hk check --all --step ryl_markdown
	printf '[lint.rules]\nanchors = "enable"\n' >.ryl.toml
	expect_status 0 hk check --all --step ryl --step ryl_markdown
	expect_status 0 hk fix --all --step ryl --step ryl_markdown
	expect_equal "$(cat a.yaml)" $'on: push\na: yes'
}

@test "rumdl checks the length of a line only when the configuration does" {
	{
		printf '# 見出し\n\n'
		printf '`code` を使う日本語の文です。%.0s' {1..12}
		echo
	} >a.md
	expect_status 0 hk check --all --step rumdl
	printf '[MD013]\nline-length = 80\n' >.rumdl.toml
	expect_status 1 hk check --all --step rumdl
	expect_output MD013
}

@test "trailing_whitespace keeps the spaces and tabs that have a meaning" {
	printf 'a  \nb\n' >a.md
	printf 'a\tb\n1\t\n' >a.tsv
	printf '@@ -1,2 +1,2 @@\n \n-a\n+b\n' >a.patch
	expect_status 0 hk check --all --step trailing_whitespace
	echo 'a ' >a.txt
	expect_status 1 hk check --all --step trailing_whitespace
}

@test "hk fix keeps the values in YAML and TOML" {
	# osv_scanner asks a site about the lockfile.
	create_repo 'new { step = List("osv_scanner") }'
	export TOMBI_OFFLINE=true
	# Not written as curly quotes, because fix_smart_quotes also checks this file.
	local quoted=$'\xe2\x80\x9cx\xe2\x80\x9d'
	printf "a: %s\nb: '%s: y'\nc: |\n  x  \n  y\n" "$quoted" "$quoted" | tee a.yaml >a.yml
	printf 'a = "%s"\nb = """\nx  \ny"""\n' "$quoted" | tee a.toml >poetry.lock
	mkdir expected
	cp a.yaml a.yml a.toml poetry.lock expected
	echo expected >.gitignore
	git add .
	expect_status 0 hk fix --all
	local file
	for file in a.yaml a.yml a.toml poetry.lock; do
		expect_equal "$(cat "$file")" "$(cat "expected/$file")"
	done
	# The formatters remove the other spaces.
	printf 'a: 1  \n' >a.yaml
	printf 'a = 1  \n' >a.toml
	expect_status 0 hk fix --all
	expect_equal "$(cat a.yaml a.toml)" $'a: 1\na = 1'
}

@test "the steps for links, infrastructure, and Renovate run only with a configuration" {
	expect_condition renovate_deps a.md .github/renovate-tracked-deps.json '{}'
	expect_condition ansible_lint a.yaml deploy/ansible.cfg '[defaults]'
	expect_condition ansible_lint a.yaml .ansible-lint 'offline: true'
	expect_condition herb_lint a.html .herb.yml 'linter: {}'
	expect_condition herb_lint a.html Gemfile 'source "https://rubygems.org"'
	expect_condition terraform_validate .terraform.lock.hcl main.tf ''
	local step
	for step in terragrunt_hcl_fmt terragrunt_hcl_validate; do
		expect_condition "$step" a.hcl root.hcl 'locals {}'
		expect_condition "$step" .terraform.lock.hcl live/terragrunt.hcl 'locals {}'
		echo 'locals {}' >root.hcl
		expect_equal "$(step_status "$step" .terraform.lock.hcl)" skipped
		rm root.hcl
	done
}

@test "lychee runs only without flint, and leaves out lockfiles" {
	# Not written as a URL, because lychee also checks this file.
	printf '{ "a": "%s://127.0.0.1:1/a" }' http >package-lock.json
	expect_status 0 hk check --all --step lychee
	echo '[b](b.md)' >a.md
	expect_status 2 hk check --all --step lychee
	echo '[settings]' >flint.toml
	expect_equal "$(step_status lychee)" included
	expect_condition lychee_extended a.md lychee.toml ''
	echo >lychee.toml
	expect_equal "$(step_status lychee)" skipped
}

@test "mise_config_dir runs only in the directory of the global configuration" {
	echo '[tools]' >config.toml
	expect_equal "$(step_status mise_config_dir)" skipped
	mkdir -p "$XDG_CONFIG_HOME"
	ln -s "$REPO" "$XDG_CONFIG_HOME/mise"
	expect_equal "$(step_status mise_config_dir)" included
	# The two format a comment differently.
	expect_equal "$(step_status tombi_format)" skipped
}

@test "a repository without any configuration passes" {
	# Do not depend on the sites with the schemas.
	export TOMBI_OFFLINE=true ZIZMOR_OFFLINE=true
	mkdir -p .github/workflows
	printf '# 日本語の見出し\n\n`hk` を使う日本語の文です。%s\n\n1. 項目\n\n   続き\n' \
		"$(printf ' `hk` を使う日本語の文です。%.0s' {1..12})" >README.md
	printf 'enabled: true\nitems:\n  - a\n' >a.yaml
	printf '[table]\nkey = "value"\n' >config.toml
	printf 'title = "見出し"\n' >a.toml
	echo '{ "a": 1 }' >a.json
	printf 'a {\n  color: red;\n}\n' >a.css
	printf '<!doctype html>\n<html lang="ja">\n  <head>\n    <title>見出し</title>\n  </head>\n  <body></body>\n</html>\n' >a.html
	echo 'SELECT a FROM b;' >a.sql
	cat >.terraform.lock.hcl <<'HCL'
provider "registry.terraform.io/hashicorp/aws" {
  version = "5.0.0"
}
HCL
	cat >.github/workflows/ci.yaml <<'YAML'
name: ci

on: push

permissions: {}

concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true

jobs:
  test:
    runs-on: ubuntu-26.04
    timeout-minutes: 5
    permissions: {}
    steps:
      - run: echo test
YAML
	# The step gh_actions_lock requires this file, even when no workflow uses an action.
	cat >.github/workflows/actions.lock <<'YAML'
version: "v0.0.3"
workflows:
  ".github/workflows/ci.yaml": []
dependencies: {}
YAML
	pkl format --write hk.pkl >/dev/null || true
	expect_status 0 hk check --all
}

# The steps that format the file $1.
formatters() {
	hk fix "$1" --plan --json | jq -r '.steps[] | select(.status == "included") | .name' |
		grep -xE 'oxfmt|vp_check|tombi_format|ryl_format|ryl_markdown_format|rumdl|mise|mise_config_dir' | paste -sd ' ' |
		grep . || echo none
}

@test "one step formats each file, and none formats a lockfile" {
	local file actual= with_vite_plus=
	local files=(
		a.ts a.json a.css a.html a.mdx a.yaml a.yml a.toml a.md mise.toml .config/mise/config.toml
		package-lock.json npm-shrinkwrap.json packages.lock.json pnpm-lock.yaml pnpm-lock.a.yaml
		aube-lock.yaml conda-lock.yml pylock.toml pylock.dev.toml
		aqua-checksums.json PklProject.deps.json Package.resolved Cargo.toml
	)
	mkdir -p .config/mise
	for file in "${files[@]}"; do
		echo >"$file"
		actual+="$file: $(formatters "$file")"$'\n'
	done
	echo '{ "devDependencies": { "vite-plus": "1.12.0" } }' >package.json
	for file in "${files[@]}"; do
		with_vite_plus+="$file: $(formatters "$file")"$'\n'
	done
	# rumdl formats the text of Markdown, and ryl_markdown_format the YAML in it.
	local expected='a.ts: oxfmt
a.json: oxfmt
a.css: oxfmt
a.html: oxfmt
a.mdx: oxfmt
a.yaml: ryl_format
a.yml: ryl_format
a.toml: tombi_format
a.md: ryl_markdown_format rumdl
mise.toml: mise
.config/mise/config.toml: mise
package-lock.json: none
npm-shrinkwrap.json: none
packages.lock.json: none
pnpm-lock.yaml: none
pnpm-lock.a.yaml: none
aube-lock.yaml: none
conda-lock.yml: none
pylock.toml: none
pylock.dev.toml: none
aqua-checksums.json: none
PklProject.deps.json: none
Package.resolved: none
Cargo.toml: none
'
	expect_equal "$actual" "$expected"
	expect_equal "$with_vite_plus" "${expected//oxfmt/vp_check}"
}

# The steps for JavaScript and TypeScript that check src/a.ts and src/a.json.
javascript_steps() {
	hk check --all --plan --json |
		jq -r '.steps[] | select(.status == "included") | .name' |
		grep -xE 'vp_check|oxfmt|ox_lint|tsc' | sort | paste -sd ' '
}

@test "only vp_check runs with Vite+, and only oxfmt, ox_lint, and tsc without it" {
	mkdir -p src packages/a
	echo 'export const a = 1;' >src/a.ts
	echo '{}' >tsconfig.json
	expect_equal "$(javascript_steps)" 'ox_lint oxfmt tsc'
	# A package of the workspace, and a word in another place, do not count.
	echo '{ "devDependencies": { "vite-plus": "1.12.0" } }' >packages/a/package.json
	echo '{ "keywords": ["vite-plus"] }' >package.json
	expect_equal "$(javascript_steps)" 'ox_lint oxfmt tsc'
	echo '{ "devDependencies": { "vite-plus": "1.12.0" } }' >package.json
	expect_equal "$(javascript_steps)" vp_check
	cd src
	expect_equal "$(javascript_steps)" vp_check
}

@test "vp_check fails on the format, a warning, and a type error" {
	echo '{ "devDependencies": { "vite-plus": "1.12.0" } }' >package.json
	echo '{ "compilerOptions": { "strict": true } }' >tsconfig.json
	# Without `defineConfig`, because the test does not install Vite+ in the repository.
	echo 'export default { lint: { options: { typeAware: true, typeCheck: true } } };' >vite.config.ts
	echo 'export const a = 1;' >a.ts
	expect_status 0 hk fix --all --step vp_check
	expect_status 0 hk check --all --step vp_check
	echo 'export const a=1' >a.ts
	expect_status 1 hk check --all --step vp_check
	expect_output 'Formatting issues found'
	echo 'export const f = (a: number, b: number) => a === b || a < b;' >a.ts
	expect_status 1 hk check --all --step vp_check
	expect_output double-comparisons
	echo 'export const a: number = "a";' >a.ts
	expect_status 1 hk check --all --step vp_check
	expect_output TS2322
}
