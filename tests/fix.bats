# Whether the files that `hk fix` writes pass `hk check`.

load test_helper

setup() {
	create_repo
	# With one job, a step does not notice that another one changes its files, so the order counts.
	export HK_JOBS=1
}

@test "ruff_format formats what ruff fixed" {
	# ruff removes the import and leaves the blank lines after it.
	printf 'import os\n\n\ndef f():\n    return   1\n' >a.py
	git add .
	expect_status 0 hk fix --all --step ruff --step ruff_format
	expect_equal "$(cat a.py)" $'def f():\n    return 1'
	expect_status 0 hk check --all --step ruff --step ruff_format
}

@test "dclint accepts a Compose file that ryl_format formatted" {
	cat >compose.yaml <<'EOF'
name:   a
services:
  web:
    image: nginx:1.29
    ports: [ '127.0.0.1:80:80' ]
EOF
	git add .
	expect_status 0 hk fix --all --step dclint --step ryl_format
	expect_equal "$(tail -n 1 compose.yaml)" '    ports: [127.0.0.1:80:80]'
	expect_status 0 hk check --all --step dclint --step ryl_format
}

# Check that the step $1 formats what stylelint fixed.
formats_after_stylelint() {
	echo '{ "rules": { "color-hex-length": "short" } }' >.stylelintrc.json
	# With the short colors, the gradient fits on one line.
	printf 'a {\n  background: linear-gradient(\n%s    #ffffff\n  );\n}\n' \
		"$(printf '    #000000,\n%.0s' {1..7})"$'\n' >a.css
	git add .
	expect_status 0 hk fix --all --step stylelint --step "$1"
	expect_equal "$(sed -n 2p a.css)" \
		'  background: linear-gradient(#000, #000, #000, #000, #000, #000, #000, #fff);'
	expect_status 0 hk check --all --step stylelint --step "$1"
}

@test "oxfmt formats what stylelint fixed" {
	formats_after_stylelint oxfmt
}

@test "vp_check formats what stylelint fixed" {
	echo '{ "devDependencies": { "vite-plus": "1.12.0" } }' >package.json
	formats_after_stylelint vp_check
}

@test "a second hk fix changes nothing, and hk check passes" {
	# osv_scanner asks a site about the lockfile.
	create_repo 'new { step = List("osv_scanner") }'
	# Do not depend on the sites with the schemas.
	export TOMBI_OFFLINE=true ZIZMOR_OFFLINE=true
	printf -- '---\ntitle:   "見出し"\ntags: [ a,b ]\n---\n\n# 日本語の見出し\n\n\n* 項目\n* `hk`  を使う\n\n| 列 | 説明 |\n|--|--|\n| a | 日本語の説明 |\n\n```yaml\na:   1\n```\n' >a.md
	printf '# コメント\nname:   "日本語"\nitems:\n- a\n-   b: { c: 1 }\n' >a.yaml
	printf '# コメント\ntitle   = "見出し"\n[table]\nitems = [ 1,2 ]\n' >a.toml
	printf '{"title":"見出し",\n"items":[1,2]}' >a.json
	printf '[tools]\n' >mise.toml
	printf "lockfileVersion:   '9.0'\nsettings: { a: 1 }\n" >pnpm-lock.yaml
	cp pnpm-lock.yaml ../expected-lock.yaml
	pkl format --write hk.pkl >/dev/null || true
	git add .
	expect_status 0 hk fix --all
	git add .
	expect_status 0 hk fix --all
	expect_equal "$(git diff)" ''
	expect_status 0 hk check --all
	# Every file was formatted.
	expect_equal "$(cat a.yaml)" $'# コメント\nname: 日本語\nitems:\n  - a\n  - b: {c: 1}'
	expect_equal "$(cat pnpm-lock.yaml)" "$(cat ../expected-lock.yaml)"
	expect_equal "$(cat a.toml)" $'# コメント\ntitle = "見出し"\n\n[table]\nitems = [1, 2]'
	expect_equal "$(cat a.json)" '{ "title": "見出し", "items": [1, 2] }'
	expect_equal "$(head -n 4 a.md)" $'---\ntitle: 見出し\ntags: [a, b]\n---'
}
