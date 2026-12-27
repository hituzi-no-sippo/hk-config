# What the steps write to the log about the secrets in the files. Anyone can read the log of the CI of a
# public repository.

load test_helper

# Fake secrets. Split, so that no tool reports them in this repository.
GITHUB_TOKEN_IN_FILE='ghp_''qOomCIZBWchHR4v5FPp9UiQRS9CyigrCkXXuIJQPfe63f12a'
SLACK_TOKEN_IN_FILE='xo''xb-229090314224-691247287811-FAKE5lrlR3O9eYVKf4eKpras'

# Another text on the line of a secret.
REST_OF_LINE=correct-horse-battery-staple

# The steps that look for secrets, and the exit status of each tool when it finds one.
declare -gA FOUND=([betterleaks]=1 [kingfisher]=200 [trufflehog]=183)

setup() {
	create_repo
}

# Write a secret of one line to token.txt, and one of many lines to key.txt.
add_secrets() {
	printf "token = \"%s\" # $REST_OF_LINE\n" "$GITHUB_TOKEN_IN_FILE" "$SLACK_TOKEN_IN_FILE" >token.txt
	openssl genrsa 2048 >key.txt 2>/dev/null
	git add token.txt key.txt
}

# Require the last `run` to hide the secrets of `add_secrets`. $1: the file with the key.
expect_hidden_secrets() {
	expect_hidden "$GITHUB_TOKEN_IN_FILE"
	expect_hidden "$SLACK_TOKEN_IN_FILE"
	expect_hidden "$REST_OF_LINE"
	expect_hidden_key "$1"
}

# Require the last `run` to hide every line of the key in the file $1.
expect_hidden_key() {
	local line
	while IFS= read -r line; do
		expect_hidden "$line"
	done < <(sed '/^-----/d' "$1")
}

@test "typos does not show the rest of the line" {
	# Split, so that the typos step of this repository does not report it.
	local typo='te''h' secret=correct-horse-battery-staple
	echo "$typo password = $secret" >a.txt
	git add .
	expect_status 2 hk check --all --step typos
	expect_output "a.txt:1:1: error: \`$typo\` should be \`the\`"
	expect_hidden "$secret"
}

@test "the steps that look for secrets show where they are, but not what they are" {
	local step
	add_secrets
	for step in "${!FOUND[@]}"; do
		expect_status "${FOUND[$step]}" hk check --all --step "$step"
		expect_output token.txt
		expect_output key.txt
		expect_hidden_secrets key.txt
	done
}

# hk 2.19.0 takes a file that starts with `-----BEGIN ` for a binary file. `hk test` does not check the
# types of the files, so the tests of the steps pass without these files.
@test "each step finds a file that has only a private key" {
	# hk also shows the first file of a step, which is hk.pkl here.
	local step file files=(id_rsa server.pem key.txt id_ed25519 server.key)
	for file in id_rsa server.pem key.txt; do
		openssl genrsa 2048 >"$file" 2>/dev/null
	done
	ssh-keygen -q -t ed25519 -N '' -f id_ed25519
	openssl ecparam -name prime256v1 -genkey -noout -out server.key
	git add "${files[@]}"
	for step in "${!FOUND[@]}" detect_private_key; do
		expect_status "${FOUND[$step]:-1}" hk check --all --step "$step"
		for file in "${files[@]}"; do
			expect_output "$file"
			expect_hidden_key "$file"
		done
	done
}

# hk runs a step without `types` and `glob` even when it has no file for the step, and then the tools fail.
@test "the steps pass when the only file has a NUL byte" {
	local step
	git add hk.pkl
	git commit --quiet --no-verify --message 'chore: add hk.pkl'
	printf 'a\0b' >a.png
	git add a.png
	for step in "${!FOUND[@]}" detect_private_key; do
		expect_status 0 hk check --step "$step"
	done
}

# Commit the files of `add_secrets`, and remove them in the next commit. $1: a word for the message.
commit_removed_secrets() {
	add_secrets
	cp key.txt "$BATS_TEST_TMPDIR"
	git commit --quiet --no-verify --message "feat: add ${1:-secrets}"
	git rm --quiet token.txt key.txt
	git commit --quiet --no-verify --message 'feat: remove secrets'
}

# Run the command $3... with only the step $2 of those that look for secrets. Require the exit status $1.
expect_status_with() {
	local expected=$1 step=$2
	shift 2
	HK_SKIP_STEPS=$(printf '%s\n' "${!FOUND[@]}" detect_private_key | grep -vx "$step" | paste -sd ,) \
		expect_status "$expected" "$@"
}

# Require the last `run` to write $1. hk also shows the script of a step, which has the text in an `echo`.
expect_message() {
	output=$(grep -v 'echo "' <<<"$output") expect_output "$1"
}

# Require a push of $1 to fail in each of the three steps, because of a secret.
expect_found_by_each_step() {
	local step
	for step in "${!FOUND[@]}"; do
		expect_status_with 1 "$step" git push origin "$1"
		expect_output "$step – ERROR"
		expect_output token.txt
	done
	expect_equal "$(git ls-remote origin "refs/heads/$1")" ''
}

@test "a commit runs only betterleaks" {
	create_remote
	add_secrets
	# When a step fails, hk stops the others, so skip the other steps that find the secrets.
	HK_SKIP_STEPS=detect_private_key expect_status 1 git commit --message 'feat: add secrets'
	expect_output 'betterleaks – ERROR'
	expect_hidden_secrets key.txt
}

@test "a commit and a push of a file that has only a private key fail in each step" {
	local step
	create_remote
	openssl genrsa 2048 >id_rsa 2>/dev/null
	# hk also shows the first file of a step.
	echo a >a.txt
	git add a.txt id_rsa
	# The other two steps do not run before a commit.
	for step in betterleaks detect_private_key; do
		expect_status_with 1 "$step" git commit --message 'feat: add a key'
		expect_output "$step – ERROR"
		expect_output id_rsa
		expect_hidden_key id_rsa
	done
	git commit --quiet --no-verify --message 'feat: add a key'
	for step in "${!FOUND[@]}" detect_private_key; do
		expect_status_with 1 "$step" git push origin topic
		expect_output "$step – ERROR"
		expect_output id_rsa
		expect_hidden_key id_rsa
	done
	expect_equal "$(git ls-remote origin refs/heads/topic)" ''
}

@test "a push fails in each step when a later commit removed the secrets, without showing them" {
	local step commit
	create_remote
	# The message has a secret too.
	commit_removed_secrets "$SLACK_TOKEN_IN_FILE"
	commit=$(git rev-parse HEAD~1)
	for step in "${!FOUND[@]}"; do
		expect_status_with 1 "$step" git push origin topic
		expect_output "$step – ERROR"
		expect_output token.txt
		expect_output key.txt
		expect_output "${commit:0:7}"
		expect_hidden_secrets "$BATS_TEST_TMPDIR/key.txt"
	done
	expect_equal "$(git ls-remote origin refs/heads/topic)" ''
}

@test "the first push of a branch finds the secrets in the commits of main that are not pushed" {
	create_remote
	git switch --quiet main
	commit_removed_secrets
	git switch --quiet --create other
	expect_found_by_each_step other
}

@test "the first push of a branch fails without origin/HEAD, and says how to set it" {
	local step
	create_remote
	git remote set-head origin --delete
	git switch --quiet main
	commit_removed_secrets
	git switch --quiet --create other
	for step in "${!FOUND[@]}"; do
		expect_status_with 1 "$step" git push origin other
		expect_message 'Run this, and push again: git remote set-head origin -a'
	done
	git remote set-head origin -a
	expect_found_by_each_step other
	# hk prefers this setting to origin/HEAD.
	echo 'default_branch = "main"' >>hk.pkl
	expect_status_with 1 betterleaks git push origin other
	expect_message 'Set default_branch in hk.pkl to a branch of the remote, such as origin/main.'
	expect_equal "$(git ls-remote origin refs/heads/other)" ''
}

@test "the first push to an empty remote checks every commit" {
	create_remote
	git init --quiet --bare "$BATS_TEST_TMPDIR/empty.git"
	git remote remove origin
	git remote add origin "$BATS_TEST_TMPDIR/empty.git"
	commit_removed_secrets
	expect_found_by_each_step topic
}

@test "a push without secrets succeeds, whatever the remote has" {
	create_remote
	git commit --quiet --allow-empty --message 'feat: add nothing'
	expect_status 0 git push origin topic
	# The commit of the remote is not in the new history, and no branch has it, as after a push to a URL.
	git commit --quiet --amend --allow-empty --message 'feat: add nothing again'
	git branch --quiet --delete --remotes origin/topic
	expect_status 0 git push --force origin topic
	git tag --annotate v1 --message v1
	expect_status 0 git push origin v1
	expect_status 0 git push origin --delete topic
	expect_equal "$(git ls-remote --heads origin | cut -f 2)" refs/heads/main
}

@test "a push that replaces the commits of the remote finds the secrets" {
	local step commit
	create_remote
	git commit --quiet --allow-empty --message 'feat: add nothing'
	git push --quiet origin topic
	commit=$(git ls-remote origin refs/heads/topic)
	git reset --quiet --hard main
	commit_removed_secrets
	for step in "${!FOUND[@]}"; do
		expect_status_with 1 "$step" git push --force origin topic
		expect_output token.txt
	done
	# Another clone replaced the commits, so this one does not have them.
	git clone --quiet "$BATS_TEST_TMPDIR/remote.git" "$BATS_TEST_TMPDIR/other"
	git -C "$BATS_TEST_TMPDIR/other" switch --quiet topic
	git -C "$BATS_TEST_TMPDIR/other" commit --quiet --amend --allow-empty --message 'feat: change nothing'
	git -C "$BATS_TEST_TMPDIR/other" push --quiet --force origin topic
	for step in "${!FOUND[@]}"; do
		expect_status_with 1 "$step" git push --force origin topic
		expect_output token.txt
	done
	[ "$(git ls-remote origin refs/heads/topic)" != "$commit" ]
	expect_equal "$(git ls-remote origin refs/heads/topic | cut -f 1)" "$(git -C "$BATS_TEST_TMPDIR/other" rev-parse HEAD)"
}

# trufflehog scans a clone, which does not have such a commit, so its step fails without a scan.
@test "a push of a commit that no branch has fails in each step when it has secrets" {
	local step commit
	create_remote
	commit_removed_secrets
	commit=$(git rev-parse HEAD)
	git reset --quiet --hard main
	for step in "${!FOUND[@]}"; do
		expect_status_with 1 "$step" git push origin "$commit:refs/heads/topic"
		expect_output "$step – ERROR"
	done
	expect_equal "$(git ls-remote origin refs/heads/topic)" ''
}

# Each of these places has one tool that looks there.
@test "a push finds a secret in a merge commit and in a commit message" {
	create_remote
	git commit --quiet --allow-empty --message "feat: use $SLACK_TOKEN_IN_FILE" --no-verify
	expect_status 1 git push origin topic
	expect_output 'trufflehog – ERROR'
	expect_output 'commit message:'
	expect_hidden "$SLACK_TOKEN_IN_FILE"

	git reset --quiet --hard main
	git commit --quiet --allow-empty --message 'feat: add nothing'
	git switch --quiet --create other main
	git commit --quiet --allow-empty --message 'feat: add nothing else'
	git merge --quiet --no-commit --no-ff topic
	add_secrets
	git commit --quiet --no-verify --message 'feat: merge topic'
	git rm --quiet token.txt key.txt
	git commit --quiet --message 'feat: remove secrets'
	expect_status 1 git push origin other
	expect_output 'kingfisher – ERROR'
	expect_output token.txt
	expect_equal "$(git ls-remote --heads origin | cut -f 2)" refs/heads/main
}

@test "the command of CI checks the commits in a clone without origin/HEAD" {
	local step steps=(--step betterleaks --step kingfisher --step trufflehog)
	create_remote
	git commit --quiet --allow-empty --message 'feat: add nothing'
	git push --quiet --no-verify origin topic
	git switch --quiet --create other
	commit_removed_secrets
	git push --quiet --no-verify origin other
	# Like actions/checkout, which makes no branch and no origin/HEAD.
	git init --quiet "$BATS_TEST_TMPDIR/ci"
	cd "$BATS_TEST_TMPDIR/ci"
	git remote add origin "$BATS_TEST_TMPDIR/remote.git"
	git fetch --quiet origin '+refs/heads/*:refs/remotes/origin/*'
	expect_status 128 git rev-parse --verify refs/remotes/origin/HEAD
	git checkout --quiet --detach origin/topic
	expect_status 0 hk run pre-push --from-ref origin/main --to-ref HEAD "${steps[@]}"
	git checkout --quiet --detach origin/other
	for step in "${!FOUND[@]}"; do
		expect_status_with "${FOUND[$step]}" "$step" hk run pre-push --from-ref origin/main --to-ref HEAD "${steps[@]}"
		expect_output token.txt
	done
}

@test "the command of CI fails in a shallow clone that does not have every commit" {
	local step
	create_remote
	commit_removed_secrets
	git push --quiet --no-verify origin topic
	git init --quiet "$BATS_TEST_TMPDIR/ci"
	cd "$BATS_TEST_TMPDIR/ci"
	git fetch --quiet --depth 1 "$BATS_TEST_TMPDIR/remote.git" '+refs/heads/*:refs/remotes/origin/*'
	git checkout --quiet --detach origin/topic
	for step in "${!FOUND[@]}"; do
		expect_status_with 1 "$step" hk run pre-push --from-ref origin/main --to-ref HEAD --step "$step"
		expect_message 'Fetch the whole history: git fetch --unshallow'
	done
}

# Run hk with $3..., and only the step $2. Require the exit status $1, and an annotation and a summary
# without the secrets of `add_secrets`.
expect_hidden_in_actions() {
	local expected=$1 step=$2
	shift 2
	rm -f "$GITHUB_STEP_SUMMARY"
	expect_status "$expected" hk "$@" --step "$step"
	expect_output "::error title=hk%3A $step"
	expect_hidden_secrets "$BATS_TEST_TMPDIR/key.txt"
	output=$(<"$GITHUB_STEP_SUMMARY")
	expect_output "Output of <code>$step</code>"
	expect_output key.txt
	expect_hidden_secrets "$BATS_TEST_TMPDIR/key.txt"
}

# In GitHub Actions, hk copies the output of a failed step to an annotation and to the summary of the job.
@test "the annotations and the summary of GitHub Actions hide the secrets" {
	local step
	create_remote
	add_secrets
	cp key.txt "$BATS_TEST_TMPDIR"
	export GITHUB_ACTIONS=true GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/summary.md"
	for step in "${!FOUND[@]}" detect_private_key; do
		expect_hidden_in_actions "${FOUND[$step]:-1}" "$step" check --all
	done
	git reset --quiet --hard
	commit_removed_secrets
	for step in "${!FOUND[@]}"; do
		expect_hidden_in_actions "${FOUND[$step]}" "$step" run pre-push --from-ref origin/main --to-ref HEAD
	done
}

# Write an hk.pkl that changes steps. $1: the entries of `steps`.
change_steps() {
	cat >hk.pkl <<EOF
amends "$ROOT/presets.pkl"

import "$ROOT/helpers.pkl"

steps = (helpers.preset(new { step = List("typos", "pkl_format") })) {
  [helpers.mainGroup] {
    steps {
$1
    }
  }
}
EOF
}

@test "betterleaks hides the secrets when a repository scans only the staged lines" {
	change_steps '["betterleaks"] { scan = "staged" }'
	add_secrets
	expect_status 1 hk run pre-commit --step betterleaks
	expect_output 'token.txt:1: github-pat'
	expect_hidden_secrets key.txt
}

# The commits change no file in the end, so hk would skip a step that has `types`.
@test "a repository can scan the commits in the hook check" {
	change_steps '["betterleaks"] { scan = "commits" }'
	git add hk.pkl
	git commit --quiet --no-verify --message 'chore: add hk.pkl'
	commit_removed_secrets
	expect_status 1 hk check --from-ref HEAD~2 --to-ref HEAD --step betterleaks
	expect_output 'key.txt:1: private-key in the commit'
	expect_hidden_secrets "$BATS_TEST_TMPDIR/key.txt"
}

# hk's pkl evaluator can lose these settings, depending on how `builtins.pkl` reads the command.
@test "a repository can change the options of betterleaks" {
	change_steps '["betterleaks"] { config = "own.toml"; extra_args = List("--disable-rule=other-rule") }'
	{
		printf '[[rules]]\nid = "own-rule"\ndescription = "own"\nregex = "own-[0-9]{8}"\n'
		printf '[[rules]]\nid = "other-rule"\ndescription = "other"\nregex = "other-[0-9]{8}"\n'
	} >own.toml
	git add .
	git commit --quiet --message 'chore: add rules'
	printf 'own-12345678\nother-12345678\n' >a.txt
	git add .
	expect_status 1 hk check --all --step betterleaks
	expect_output 'a.txt:1: own-rule'
	expect_hidden 'a.txt:2: other-rule'
	git commit --quiet --no-verify --message 'feat: add values'
	git rm --quiet a.txt
	git commit --quiet --no-verify --message 'feat: remove values'
	expect_status 1 hk run pre-push --from-ref HEAD~2 --to-ref HEAD --step betterleaks
	expect_output 'a.txt:1: own-rule in the commit'
	expect_hidden 'a.txt:2: other-rule'
}

@test "a push checks every commit when a repository chooses the files of the steps" {
	create_remote
	git switch --quiet main
	change_steps '
		["betterleaks"] { glob = "src/**" }
		["kingfisher"] { exclude = "src/**" }
		["trufflehog"] { types = List("python") }'
	git commit --quiet --no-verify --all --message 'chore: choose the files'
	git push --quiet --no-verify origin main
	git switch --quiet --create other
	commit_removed_secrets
	expect_found_by_each_step other
}

@test "a push does not look for secrets with the steps that the preset excludes" {
	create_remote 'new { step = List("typos", "pkl_format", "betterleaks", "kingfisher", "trufflehog") }'
	commit_removed_secrets
	expect_status 0 git push origin topic
	expect_equal "$(grep -cE 'betterleaks|kingfisher|trufflehog' <<<"$output")" 0
}

@test "a file with the name of an option does not stop the scan" {
	local step name
	add_secrets
	for name in --help --results=verified; do
		echo a >"./$name"
		git add -- "./$name"
		for step in "${!FOUND[@]}" detect_private_key; do
			expect_status "${FOUND[$step]:-1}" hk check --all --step "$step"
			expect_output key.txt
			# detect_private_key finds only keys.
			[ "$step" = detect_private_key ] || expect_output token.txt
		done
		git rm --quiet --force -- "./$name"
	done
}

# The other steps of hk fail for such a file, so run only the steps that look for secrets.
@test "a commit and a push of only a file with a name like an option pass in each step for secrets" {
	local step
	create_remote
	# Not `--help`, which can make a tool succeed without a scan.
	echo a >./-x
	git add -- ./-x
	for step in betterleaks detect_private_key; do
		expect_status 0 hk run pre-commit --step "$step"
		expect_output "✔ $step"
	done
	git commit --quiet --no-verify --message 'feat: add a file'
	for step in "${!FOUND[@]}" detect_private_key; do
		expect_status 0 hk run pre-push --from-ref origin/main --to-ref HEAD --step "$step"
		expect_output "✔ $step"
	done
}

@test "trufflehog fails without showing a line that is not a finding" {
	local bin="$BATS_TEST_TMPDIR/bin"
	mkdir "$bin"
	# shellcheck disable=SC2016 # expanded by the script
	printf '#!/bin/sh\necho "found %s"\nexit "$STATUS"\n' "$SLACK_TOKEN_IN_FILE" >"$bin/trufflehog"
	chmod +x "$bin/trufflehog"
	echo a >a.txt
	git add a.txt
	export PATH="$bin:$PATH"
	STATUS=183 expect_status 183 hk check --all --step trufflehog
	expect_output 'a line that is not a finding'
	expect_hidden "$SLACK_TOKEN_IN_FILE"
	STATUS=0 expect_status 1 hk check --all --step trufflehog
	expect_hidden "$SLACK_TOKEN_IN_FILE"
}

@test "kingfisher keeps its rules in a cache that it can use, or in KF_RULE_CACHE_DIR" {
	local bin="$BATS_TEST_TMPDIR/bin"
	mkdir "$bin"
	# shellcheck disable=SC2016 # expanded by the script
	printf '#!/bin/sh\necho "$KF_RULE_CACHE_DIR" >>"$LOG"\n' >"$bin/kingfisher"
	chmod +x "$bin/kingfisher"
	export LOG="$BATS_TEST_TMPDIR/log" PATH="$bin:$PATH"
	git add hk.pkl
	env -u KF_RULE_CACHE_DIR hk check --all --step kingfisher
	KF_RULE_CACHE_DIR="$BATS_TEST_TMPDIR/rule cache" hk check --all --step kingfisher
	expect_equal "$(cat "$LOG")" "/var/tmp/kingfisher-rule-cache-$(id -u)
$BATS_TEST_TMPDIR/rule cache"
}
