# Commits and pushes with the hooks that `hk install` writes.

load test_helper

# Split, so that the typos step of this repository does not report it.
TYPO='te''h'

setup() {
	create_repo
	git init --quiet --bare "$BATS_TEST_TMPDIR/remote.git"
	git remote add origin "$BATS_TEST_TMPDIR/remote.git"
	git add hk.pkl
	git commit --quiet --message 'chore: add hk.pkl'
	git push --quiet origin main
	git switch --quiet --create topic
	git push --quiet origin topic
	hk install
}

# The commit that the branch topic of the remote is at.
remote_topic() {
	git ls-remote origin refs/heads/topic | cut -f 1
}

# Commit $1 as the content of the file a.txt.
commit_file() {
	echo "$1" >a.txt
	git add a.txt
	git commit --quiet --message "feat: write $1"
}

@test "a clean commit and push succeed" {
	echo 'Hello.' >a.txt
	git add a.txt
	expect_status 0 git commit --message 'feat: add a greeting'
	expect_status 0 git push origin topic
	expect_equal "$(remote_topic)" "$(git rev-parse HEAD)"
}

@test "pre-commit fixes a file and commits the result" {
	echo 'Hello. ' >a.txt
	git add a.txt
	expect_status 0 git commit --message 'feat: add a greeting'
	expect_equal "$(git show HEAD:a.txt)" 'Hello.'
	expect_equal "$(git status --porcelain)" ''
}

@test "pre-commit stops a commit with a typo and does not change the file" {
	local before
	before=$(git rev-parse HEAD)
	echo "This is $TYPO end." >a.txt
	git add a.txt
	expect_status 1 git commit --message 'feat: add an ending'
	expect_output "\`$TYPO\` should be \`the\`"
	expect_equal "$(git rev-parse HEAD)" "$before"
	expect_equal "$(cat a.txt) $(git show :a.txt)" "This is $TYPO end. This is $TYPO end."
}

@test "pre-commit stops a commit that it cannot fix" {
	local before
	before=$(git rev-parse HEAD)
	printf '<<<<<<< a\n1\n=======\n2\n>>>>>>> b\n' >a.txt
	git add a.txt
	expect_status 1 git commit --message 'feat: add a conflict'
	expect_output check_merge_conflict
	expect_equal "$(git rev-parse HEAD)" "$before"
}

@test "commit-msg stops a commit with another message format" {
	local before
	before=$(git rev-parse HEAD)
	echo 'Hello.' >a.txt
	git add a.txt
	expect_status 1 git commit --message 'Add a greeting'
	# The message of cog, because a crash of cog stops the commit too.
	expect_output 'Missing commit type separator'
	expect_equal "$(git rev-parse HEAD)" "$before"
}

# cog 7.0.0 crashes without a name and an email in the git config. This fake cog records whether it
# finds them in the repository itself, so a mistake here does not crash the real one.
@test "commit-msg gives cog a name and an email, whatever the git config is" {
	local bin="$BATS_TEST_TMPDIR/bin" before
	mkdir "$bin"
	cat >"$bin/cog" <<'EOF'
#!/bin/sh
cat >/dev/null
echo "${GIT_DIR-unset} $(git config --local user.name) $(git config --local user.email)" >>"$LOG"
EOF
	chmod +x "$bin/cog"
	export LOG="$BATS_TEST_TMPDIR/log" PATH="$bin:$PATH"
	export GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL=a@example.com
	export GIT_COMMITTER_NAME=a GIT_COMMITTER_EMAIL=a@example.com
	git config --global --unset user.name
	git config --global --unset user.email
	expect_status 0 git commit --allow-empty --message 'feat: add nothing'
	git config user.name 'a <a@example.com>'
	before=$(cat .git/config)
	expect_status 0 git commit --allow-empty --message 'feat: add nothing'
	expect_status 0 git --git-dir="$PWD/.git" --work-tree="$PWD" commit --allow-empty --message 'feat: add nothing'
	expect_equal "$(cat "$LOG")" $'unset hk hk@example.com\nunset hk hk@example.com\nunset hk hk@example.com'
	# The step does not write to the repository of the user.
	expect_equal "$(cat .git/config)" "$before"
}

@test "commit-msg leaves no temporary files" {
	local message
	echo hk >.harper-dictionary.txt
	git add .harper-dictionary.txt
	export TMPDIR="$BATS_TEST_TMPDIR/tmp"
	mkdir "$TMPDIR"
	expect_status 0 git commit --message 'feat: add a dictionary'
	expect_equal "$(find .git -name 'COMMIT_EDITMSG?*')" ''
	# When one step fails, hk kills the other one, which then leaves its directory. The next commit
	# must not use it.
	for message in 1 2 3 4; do
		expect_status 1 git commit --allow-empty --message "Add an thing $message"
	done
	expect_equal "$(ls -A "$TMPDIR")" ''
	mkdir -p .git/COMMIT_EDITMSG.hk-cog .git/COMMIT_EDITMSG.hk-harper
	printf '[commit_types]\ndeps = { changelog_title = "Dependencies" }\n' >.git/COMMIT_EDITMSG.hk-cog/cog.toml
	expect_status 1 git commit --allow-empty --message 'deps: update hk'
	expect_output 'Commit type `deps` not allowed'
	expect_status 0 git commit --allow-empty --message 'feat: add nothing'
	expect_equal "$(find .git -name 'COMMIT_EDITMSG?*')" ''
}

# aqua and mise look for the settings of the tools from the current directory up.
@test "commit-msg runs cog inside the repository, also for a range of commits" {
	local bin="$BATS_TEST_TMPDIR/bin"
	mkdir "$bin"
	printf '#!/bin/sh\ncat >/dev/null\npwd >>"$LOG"\n' >"$bin/cog"
	chmod +x "$bin/cog"
	export LOG="$BATS_TEST_TMPDIR/log" PATH="$bin:$PATH"
	expect_status 0 git commit --allow-empty --message 'feat: add nothing'
	expect_status 0 hk run commit-msg --from-ref HEAD~1 --to-ref HEAD
	expect_equal "$(cat "$LOG")" "$REPO/.git/COMMIT_EDITMSG.hk-cog
$REPO/.git/COMMIT_EDITMSG.hk-cog"
}

@test "commit-msg fails when the message does not exist" {
	expect_status 1 hk run commit-msg typo
	expect_output 'typo is not a file'
}

@test "commit-msg accepts the messages that git writes" {
	# With a dictionary, harper runs too. It does not know the words `fixup` and `abc`.
	echo hk >.harper-dictionary.txt
	git add .harper-dictionary.txt
	expect_status 0 git commit --message 'feat: add a dictionary'
	expect_status 0 git commit --allow-empty --fixup HEAD
	expect_status 0 git commit --allow-empty --squash HEAD~1 --message 'abc'
	GIT_EDITOR=true expect_status 0 git commit --allow-empty --fixup=reword:HEAD~2
	# `git revert` skips the hook when it commits by itself, but not after a conflict.
	git revert --no-commit HEAD~3
	expect_status 0 git commit --no-edit
	expect_equal "$(git log -1 --format=%s)" 'Revert "feat: add a dictionary"'
	git revert --no-commit HEAD
	expect_status 0 git commit --no-edit
	expect_equal "$(git log -1 --format=%s)" 'Reapply "feat: add a dictionary"'
	git switch --quiet --create abc HEAD~1
	git commit --quiet --allow-empty --message 'feat: add nothing'
	expect_status 0 git merge --no-edit topic
	expect_equal "$(git log -1 --format=%s)" "Merge branch 'topic' into abc"
}

@test "commit-msg accepts another type only when cog.toml has it" {
	expect_status 1 git commit --allow-empty --message 'deps: update hk'
	expect_output 'Commit type `deps` not allowed'
	printf '[commit_types]\ndeps = { changelog_title = "Dependencies" }\n' >cog.toml
	expect_status 0 git commit --allow-empty --message 'deps: update hk'
}

# Write $1 in the editor of `git commit`, above the comments of git. The rest are arguments for git.
commit_in_editor() {
	# git runs the editor in a shell, so export the message.
	export MESSAGE=$1
	shift
	# shellcheck disable=SC2016 # expanded by the editor
	GIT_EDITOR='f() { { printf "%s\n" "$MESSAGE"; cat "$1"; } >"$1.new" && mv "$1.new" "$1"; }; f' \
		git commit "$@"
}

@test "harper checks only the message that git saves" {
	echo hk >.harper-dictionary.txt
	# The comments and the diff have words that harper does not know.
	echo 'This are an qwertyuiop.' >qwertyuiop.txt
	git add .
	expect_status 0 commit_in_editor $'feat: add a file for hk\n\nThis is a test.'
	expect_equal "$(git log -1 --format=%B)" $'feat: add a file for hk\n\nThis is a test.'
	git rm --quiet qwertyuiop.txt
	expect_status 0 commit_in_editor 'feat!: remove the file' --verbose
	expect_equal "$(git log -1 --format=%B)" 'feat!: remove the file'
	git config core.commentChar ';'
	expect_status 0 commit_in_editor 'perf: add nothing' --verbose --allow-empty
	expect_equal "$(git log -1 --format=%B)" 'perf: add nothing'
	git config --unset core.commentChar
	git config core.commentString '# '
	echo 'This are an qwertyuiop.' >asdfghjkl.txt
	git add asdfghjkl.txt
	expect_status 0 commit_in_editor 'feat: add a file' --verbose
	expect_equal "$(git log -1 --format=%B)" 'feat: add a file'
}

@test "harper accepts the parts of a message that are not prose" {
	echo hk >.harper-dictionary.txt
	git add .harper-dictionary.txt
	expect_status 0 git commit --message 'test: check a repository without any configuration'
	expect_status 0 git commit --allow-empty --message 'Feat(qwertyuiop)!: add a test'
	expect_status 0 git commit --allow-empty --message 'fix: read --all' \
		--message 'Run `hk check --all --qwertyuiop` again, or hk check --all.' \
		--message 'Cc: Qwertyuiop <a@example.com>' \
		--message $'Signed-off-by: Qwertyuiop Asdfghjkl <a@example.com>\nCo-Authored-By: Zxcvbnm <b@example.com>'
}

@test "harper stops a commit with a grammar mistake" {
	local before message
	before=$(git rev-parse HEAD)
	echo hk >.harper-dictionary.txt
	git add .harper-dictionary.txt
	for message in 'feat: add an test' $'feat: add a test\n\nThis is an test.'; do
		expect_status 1 commit_in_editor "$message"
		expect_output 'Incorrect indefinite article'
		expect_status 1 commit_in_editor "$message" --verbose
		expect_output 'Incorrect indefinite article'
	done
	expect_equal "$(git rev-parse HEAD)" "$before"
}

@test "commit-msg works in a worktree of a repository with special characters in its path" {
	# In a worktree, git passes the absolute path of the message, which is in the first repository.
	# A shell must not expand the path.
	# shellcheck disable=SC2016
	local path="$BATS_TEST_TMPDIR/"'a b $HOME $(touch pwned) "c'
	mv "$REPO" "$path"
	cd "$path"
	git worktree add --quiet -b other ../worktree
	cd ../worktree
	expect_status 0 git commit --allow-empty --message 'feat: add nothing'
	expect_status 1 git commit --allow-empty --message 'Add nothing'
	expect_output 'Missing commit type separator'
	[ ! -e pwned ]
}

# The merge is like the commit that GitHub makes for a pull request.
@test "the command of CI checks the message of each commit in a pull request" {
	commit_file topic
	git switch --quiet --detach main
	git merge --quiet --no-ff --message 'Merge topic into main' topic
	expect_status 0 hk run commit-msg --from-ref origin/main --to-ref HEAD
	git switch --quiet topic
	git commit --quiet --no-verify --allow-empty --message 'add nothing'
	git commit --quiet --allow-empty --message 'feat: add nothing'
	git switch --quiet --detach main
	git merge --quiet --no-ff --message 'Merge topic into main' topic
	expect_status 1 hk run commit-msg --from-ref origin/main --to-ref HEAD
	expect_output "commit $(git rev-parse --short=12 topic~1) (2 of 4 in origin/main..HEAD) failed"
	expect_output 'Missing commit type separator'
}

@test "pre-push stops a push and leaves the files as they are" {
	local before
	before=$(remote_topic)
	echo "This is $TYPO end." >a.txt
	git add a.txt
	git commit --quiet --no-verify --message 'feat: add an ending'
	expect_status 1 git push origin topic
	expect_output typos
	expect_equal "$(remote_topic)" "$before"
	expect_equal "$(cat a.txt)" "This is $TYPO end."
}

@test "pre-push stops a commit without a signature, unless the step is excluded" {
	local before
	before=$(remote_topic)
	git commit --quiet --no-verify --allow-empty --no-gpg-sign --message 'feat: add nothing'
	expect_status 1 git push origin topic
	expect_output 'signed_commits – ERROR'
	expect_output 'These commits of refs/heads/topic have no signature:'
	expect_equal "$(remote_topic)" "$before"
	sed -i 's/preset(new {})/preset(new { step = List("signed_commits") })/' hk.pkl
	expect_status 0 git push origin topic
}

@test "an excluded step does not stop a commit" {
	create_repo 'new { group = List("commit-msg") }'
	git add hk.pkl
	expect_status 0 git commit --message 'Exclude the commit message steps'
}

@test "a commit on main fails" {
	local before
	git switch --quiet main
	before=$(git rev-parse HEAD)
	echo 'Hello.' >a.txt
	git add a.txt
	expect_status 1 git commit --message 'feat: add a greeting'
	expect_output no_commit_to_branch
	expect_equal "$(git rev-parse HEAD)" "$before"
}

@test "a merge into main succeeds" {
	commit_file topic
	git switch --quiet main
	expect_status 0 git merge --no-ff --no-edit topic
	expect_equal "$(git show main:a.txt)" topic
	expect_equal "$(git rev-parse main^2)" "$(git rev-parse topic)"
}

@test "the commit that ends a merge with conflicts succeeds on main" {
	commit_file topic
	git switch --quiet --create other main
	commit_file other
	git switch --quiet main
	git merge --quiet --no-ff --no-edit other
	expect_status 1 git merge --no-ff topic
	echo both >a.txt
	git add a.txt
	# hk stashes this change, and the stash must not hide that a merge is going on.
	echo '// unstaged' >>hk.pkl
	expect_status 0 git commit --no-edit
	expect_equal "$(git show main:a.txt)" both
	expect_equal "$(git rev-parse main^2)" "$(git rev-parse topic)"
	expect_equal "$(git status --porcelain)" ' M hk.pkl'
}

@test "tombi and zizmor stay off the network before a commit and a push, but not in check" {
	local bin="$BATS_TEST_TMPDIR/bin" tool
	mkdir "$bin"
	for tool in tombi zizmor; do
		# shellcheck disable=SC2016 # expanded by the script
		printf '#!/bin/sh\necho "%s ${%s_OFFLINE-unset}" >>"$LOG"\n' "$tool" "${tool^^}" >"$bin/$tool"
		chmod +x "$bin/$tool"
	done
	export LOG="$BATS_TEST_TMPDIR/log" PATH="$bin:$PATH"
	mkdir -p .github/workflows
	echo 'a = 1' >a.toml
	echo 'name: ci' >.github/workflows/ci.yaml
	git add .

	hk run pre-commit --step tombi --step zizmor
	expect_equal "$(sort "$LOG")" $'tombi true\nzizmor true'
	rm "$LOG"
	git commit --quiet --no-verify --message 'ci: add a workflow'
	hk run pre-push --from-ref HEAD~1 --to-ref HEAD --step tombi --step zizmor </dev/null
	expect_equal "$(sort "$LOG")" $'tombi true\nzizmor true'
	rm "$LOG"
	hk check --all --step tombi --step zizmor
	expect_equal "$(sort "$LOG")" $'tombi unset\nzizmor unset'
}
