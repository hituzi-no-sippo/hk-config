# hk-config

hk の pkl のプリセット。使う側は `presets.pkl` を `amends` し、`steps = helpers.preset(new { ... })` で除外する step と group を選ぶ。

## ツールを入れる

- aqua で入れられるもの:
  `imports/<種類>.yaml` に足す。`<種類>` は、そのツールを使う `groups/` のファイルと同じ名前にする。`aqua.yaml` がまとめて読む。checksum は linux/amd64 だけを対象にする (pkl には macOS の amd64 版がない)
- このリポジトリの作業だけで使うもの (`go-task`、`git-cliff`):
  `aqua.yaml` に直接足す。`imports/` には、`groups/` に同じ名前のファイルがある種類しか置けない
- aqua で入れられないもの:
  mise で入れる
- テストで使う gem (`rubocop`):
  `tests/run.sh` が rv で入れる。gem と Ruby の版は `tests/run.sh` に書く
- どれでも入れられないもの:
  入れる前に使用者に聞く

ツールと GitHub Actions の action は、公開から 3 日以上たった版を選ぶ。

aqua で入る oxfmt は stdin を読めず (`--stdin-filepath`)、hk の oxfmt の builtin が動かない。oxfmt は mise の `npm:oxfmt` で入れる。
PATH で aqua の oxfmt が先に見つかると、`hk check` は通るが `hk fix` が失敗する。`oxfmt --version` が `mise.toml` のバージョンでなければ、`PATH="$(mise where npm:oxfmt)/bin:$PATH"` で先に置く。

## 確かめる

```bash
hk validate
hk check --all
```

`hk.pkl` はこのリポジトリのプリセットを使う。

`mise exec -- hk ...` で実行しない。mise のグローバルの設定に別の hk があると、`aqua.yaml` の hk より先に見つかる。`hk --version` が `aqua.yaml` のバージョンか確かめる。

### テスト

プリセット、`groups/`、`steps/`、`helpers.pkl`、ツールの版を変えたら、次でテストをまとめて動かす。CI も同じスクリプトを動かす。

```bash
tests/run.sh
```

| 確かめること                          | 書く場所                                               |
| ------------------------------------- | ------------------------------------------------------ |
| 1 つの step の動き                    | step の `tests`。`hk test` が `hk-test.pkl` から動かす |
| hook ごとに動く step と、除外         | `tests/plan.bats`。`hk <hook> --plan` の結果を比べる   |
| 本物の git での commit と push        | `tests/git-hooks.bats`                                 |
| `hk fix` の後に `hk check` が通ること | `tests/fix.bats`                                       |
| 条件と、対象から外すファイル          | `tests/conditions.bats`                                |
| 秘密情報を見つけ、値をログに出さない  | `tests/secrets.bats`                                   |
| 生成ファイルも調べる step             | `tests/generated.bats`                                 |
| `steps/` の step を、使う側で読むこと | `tests/own-steps.bats`                                 |
| 署名のないコミットの push が止まる    | `tests/signed-commits.bats`                            |
| リリースの手順                        | `tests/release.bats`                                   |

`hk-test.pkl` を直接 `hk test` で動かさない。テストは一時ディレクトリで動くので、`tests/run.sh` が指す `AQUA_GLOBAL_CONFIG` と `PATH` がないと、別の版のツールで動く。

step を足す、変えるときは、テストも同じ変更に入れる。

- hk の設定のまま使う builtin:
  hk に付いているテストが、そのまま動く。`tests/plan.bats` の `add_files` のファイルに当たる step なら、`all_steps` に名前を足す。どのリポジトリでも動く step なら `common_steps` に足す
- 設定を変える builtin:
  `groups/<種類>.pkl` の `customSteps` で `tests` を書く。hk に付いているテストのうち合わないものを書き直す
- `steps/` の自作の step:
  `steps/<name>.pkl` に `tests` を書く。プリセットに入れない step も、`tests/run.sh` が動かす。使う側のリポジトリで動くことは、`tests/own-steps.bats` で確かめる (`signed_commits` は `tests/signed-commits.bats`)
- テストが付いていない step:
  `tests/scope.pkl` の `stepsWithoutTests` に、理由と名前を書く。書かないと失敗する
- `step_condition` か `exclude` を書いた step:
  `hk test` は条件を見ない。`tests/conditions.bats` で、条件に合うリポジトリと合わないリポジトリを作って確かめる。設定ファイルがあるときだけ動く step は、`expect_condition` で確かめる
- `groups/` に足した種類:
  `tests/scope.pkl` の `testedGroups` か `untestedGroups` に名前を足す。`testedGroups` に入れたら、ツールを `imports/` か `mise.toml` に足す

`gh_actions_lock` の `fix creates missing lockfile` は GitHub の API を呼び、`aqua_update_checksum` の `fix bad file` は GitHub から registry を読む。ネットワークのエラーや、`actions.lock` がないという `No such file or directory` で失敗したら、ネットワークと `gh auth status` を確かめる。

`tests` に書くテストには、`tmpdir = true` を付けるか、パスに `{{tmp}}` を使う。どちらもないと、このリポジトリの中で動く。

`hk test` は、1 件も見つけなくても成功する。`tests/run.sh` は先に、`hk test --list` を pkl の CLI で作った一覧 (`tests/expected-tests.pkl`) と比べ、足りなければ失敗する。

ツールの版を上げてテストが失敗したら、原因で直し方を分ける。どちらも、理由と、hk かツールの Issue か PR の URL をコメントに書き、hk が直したら消す。

- プリセットの設定が新しい版で動かない:
  `groups/` で設定を上書きする
- hk に付いているテストの例が古いだけ:
  `groups/` で `tests` だけを上書きする (例: `groups/javascript.pkl` の `ox_lint`)

### 外のリポジトリで試す

一時ディレクトリのような外のリポジトリでは、このリポジトリの `aqua.yaml` が効かず、グローバルの hk と pkl が動く。`AQUA_GLOBAL_CONFIG` で `aqua.yaml` を指す。

```bash
unset AQUA_CONFIG
export AQUA_GLOBAL_CONFIG=<hk-config のパス>/aqua.yaml
```

`AQUA_CONFIG` は使わない。aqua は、試すリポジトリの `aqua.yaml` より `AQUA_CONFIG` を先に読むので、`aqua_update_checksum` の step が hk-config の `aqua-checksums.json` を書き換える。

`AQUA_GLOBAL_CONFIG` を指さずにグローバルの pkl 0.32.1 で `pkl eval` を実行すると、使う側の `helpers.preset(new { ... })` が `Cannot tell which parent to amend` で失敗する。プリセットの不具合ではなく、`aqua.yaml` の pkl なら通る。

`typos` の step は、誤りを見つけると直さずに失敗する。ツールの名前のような辞書にない語も誤りとみなすので (例: `sherif` を `sheriff` に)、直すと正しい語が書き換わったままコミットされるため。
正しい語は `_typos.toml` に足す。本当の誤りは手で直すか、`typos --write-changes <ファイル>` で直して差分を確かめる。
指摘は `--format brief` で出す。ほかの形式は誤りのある行をそのまま出すので、同じ行にある秘密情報がログに残る。

## main への変更は PR を通す

main へ直接 push しない。ブランチを push して PR を作り、CI の `required` が通ってから、GitHub で merge commit としてマージする (squash と rebase は使わない)。

```bash
gh pr merge <number> --merge --delete-branch
```

PR の題名は、コミットメッセージと同じ Conventional Commits の形で書く。リリースノートに、そのまま載るため。使う側の設定を壊す変更には `feat!:` のように `!` を付ける。

CI を待たずに離れるときは `--auto` を足す。`required` が通ると、GitHub がマージする。

main の ruleset (`main-pull-request`) が、main への直接の push と、`required` が通っていない PR のマージを止める。所有者の例外はない。`required` は、GitHub Actions が出した結果だけを数える。

## リリース

`docs/releasing.md` の手順で、`v0.1.0` の形のタグを出す。使う側はタグを指定してプリセットを読む。
hk は一度読んだタグを読み直さないので、出したタグは付け直さず、次の版を出す。

## CI

`.github/workflows/ci.yaml` が、PR と main への push で `hk check --all` (`lychee` を除く)、`gh-actions-lock --verify`、`tests/run.sh` を実行する。
`--verify` は、`actions.lock` の SHA がタグと合っているかを GitHub に問い合わせる。`hk check` は問い合わせないので、手元の `hk check` が通っても CI で失敗することがある。

PR では、`check` のジョブが、PR のコミットを 1 つずつ秘密情報の 3 つの step で調べる。`hk check` はファイルだけを調べ、後のコミットで消した秘密情報を見逃すため。履歴が要るので、checkout に `fetch-depth: 0` を付ける。

```bash
hk run pre-push --from-ref origin/main --to-ref HEAD --step betterleaks --step kingfisher --step trufflehog
```

同じジョブが、PR のコミットメッセージも 1 つずつ `commit-msg` の hook の step で調べる。hook を入れ忘れた PC や `--no-verify` でのコミットを見つけるため。失敗したコミットで止まるので、直した後にもう一度動かすと、次の誤りが分かる。

```bash
hk run commit-msg --from-ref origin/main --to-ref HEAD
```

GitHub Actions の中では、hk が指摘を annotation と job summary にも書く。失敗した step の出力がそのまま写る。秘密情報の step は、値を出力に出さないように書く。`newlines` のように誤りのある行を出す step は、その行の値をログにも annotation にも写す。`tests/run.sh` は、テストが動かす hk が job summary に書かないように、`GITHUB_ACTIONS` と `GITHUB_STEP_SUMMARY` を外す。

- CI で見つけた秘密情報は、もう push されている。コミットを消すのではなく、鍵を無効にする
- ジョブを足すときは、`required` の `needs` にも足す。マージの条件にするのは `required` だけなので、忘れると、足したジョブが失敗してもマージできる
- 外のサイトを見る検査 (`lychee`) は、別のジョブ `links` で動かし、`needs` に入れない。外のサイトの障害で、関係のない PR が止まるため。GitHub に問い合わせる `gh-actions-lock` だけは例外にする。GitHub が止まっていれば、CI もマージも動かないため
- `paths` でワークフローごと飛ばさない。`required` の結果が出ず、PR が待ちのまま止まる

`uses:` には完全なバージョンのタグ (`@v7.0.1`) を書く。SHA は `.github/workflows/actions.lock` に記録する。`uses:` を変えたら、次で書き直す。

```bash
gh-actions-lock
```

別のリポジトリの reusable workflow は `actions.lock` に入らないので、`uses:` に `@<SHA> # <タグ>` の形で書く。

## hk は pkl を pklr で評価する

hk v2 は `pkl` コマンドではなく、自前の評価器 pklr で `hk.pkl` を読む。pklr は pkl の一部しか実装していないので、`helpers.pkl` や `groups/` を変えたら `hk validate` と `pkl eval hk.pkl` の両方で確かめる。

- 型を書かない `new { ... }` を、クラスを型にした引数に渡すと、pklr はプロパティを読めない。`helpers.preset` の引数を `Dynamic` にし、`getPropertyOrNull` で読んでいるのはこのため
- `groups/` のファイルが `import` したモジュールは、`group.pkl` の中でも使っていないと読めない (`builtins.pkl` は使っている)。`Expected Mapping entry of type ... got ... Null` で失敗する。`group.pkl` に `import` を書くだけでは足りない。関数は `group.pkl` か `builtins.pkl` に置く
- `unknown` は pkl の予約語なので、変数の名前に使えない

## builtin の名前

hk の `Builtins.pkl` は、プリセットが読む hk のバージョン (`presets.pkl` の package の URL) のものを使う。hk の main にだけある builtin は、その builtin が入ったリリースに hk を上げるまで使えない。

builtin は 1 つずつ書き足さない。`builtins.pkl` が hk の `Builtins` を読み、`helpers.pkl` が次のように分ける。

- `groups/` のファイルに名前がある:
  その group に入れて有効にする
- `excludedBuiltins` に名前がある:
  有効にしない。外す理由の下に名前を書く
- どちらにもない (hk を上げて増えた builtin):
  `ungrouped` group に入れて有効にする

増えた builtin がコミットメッセージを調べるもの (コマンドに `{{commit_msg_file}}` がある) なら、`groups/commit-msg.pkl` か `excludedBuiltins` に名前を足す。`ungrouped` のままだと、メッセージのファイルがない `check` や `pre-commit` でも動くため。

### 種類ごとのファイル

`groups/<種類>.pkl` は `group.pkl` を `amends` し、その種類の step を書く。ファイルを足したら、`helpers.pkl` の `groupFiles` にも 1 行足す。忘れると `hk check` の `enabled_steps` が失敗する。

- hk の設定のまま使う builtin:
  `builtinNames` に名前を書く
- 設定を変える builtin:
  `customSteps` に書く。書き方は `group.pkl` のコメントにある。`steps` を上書きすると、pklr では上書きした step がコマンドを失って動かなくなり、ほかの step は `ungrouped` に移る。`pkl eval` は正しい結果を出し、`hk validate` は警告だけで通るので、気づきにくい
- `steps/` の自作の step:
  `customSteps` に、`["<name>"] = import("../steps/<name>.pkl").<name>` と書く。ファイルの先頭に `import "../steps/<name>.pkl"` と書くと、pklr が `Expected Mapping entry of type ... got ... Null` で失敗する

設定ファイルがないと失敗する step や、`glob` が広すぎて関係のないリポジトリでも動く step には、`customSteps` で `step_condition = module.hasFile(List("**/deny.toml"))` のように条件を書く。`hasFile` は `group.pkl` にあり、リポジトリのルートからのパスを git の `glob` で探す。
git が無視するファイルは数えない。CI にないファイルで、手元だけ step が動くのを防ぐため。

種類は、置き場所と `helpers.preset` の `group` での除外の単位で、hk に渡す Group とは別。hk は前の Group が終わるまで次を始めないので、`helpers.preset` は種類を次の 4 つの Group にまとめる。

- `helpers.gitGroup`:
  `git`。最初に動かす。hk は Group の step が失敗すると次の Group を始めないので、マージの衝突の印が残ったファイルを、後の step が書き換えない。Markdown と reST では、見出しの下線と見分けられないので、衝突の印を調べない
- `helpers.textGroup`:
  `text` と `spelling`。`text` はどのテキストも書き換えるので、整形する step より先に終わらせる。同じ Group に入れると、`ryl_markdown_format` が整形した Markdown の中の YAML に、`fix_smart_quotes` が要らない引用符を作り、`hk fix` の後の `hk check` が失敗する。`typos` は書き換えないが、誤りを見つけると `hk fix` は整形に進まずに止まる
- `helpers.mainGroup`:
  残りの全部
- `helpers.commitMsgGroup`:
  `commit-msg`

同じ Group の step が 1 つ失敗すると、hk は動いている途中の step も止める。例えば `xmllint` が失敗した `hk fix` では、`oxfmt` の整形が終わらない。失敗を直してから、もう一度 `hk fix` を実行する。

同じ Group の中では、step の順番は決まっていない。リントの `fix` が残した形を整形する step には、`customSteps` で `depends` にリントの step を書く (例: `groups/python.pkl` の `ruff_format`)。整形が先に終わると、`hk fix` の後の `hk check` が失敗する。同時に動ける step が多い PC では起きにくいので、`HK_JOBS=1` で確かめる。使う側がリントの step を除外すると、`helpers.preset` が `depends` からも外す。

hk 2.19.0 の `exclusive` は、Group の中では順番を守らない。順番が要る step は Group を分ける。

4 つの名前は、使う側が step を上書きするときのキーになる。

`helpers.pkl` で `import*` を使わない。手元では動くが、使う側が `hk:/git` で読むと失敗する。

使う側は、外した builtin も `helpers.builtins["<名前>"]` で足せる。`hk:/Builtins.pkl` から読むと、別の package のクラスになり、型のエラーになる。

### 生成ファイル

`presets.pkl` は `skip_generated` を有効にし、`.gitattributes` で `linguist-generated` と印を付けたファイルを step の対象から外す。整形で書き換えると、作ったツールが次に動いたときに差分が戻るため。
変えたファイルが全部生成ファイルのとき、hk は `{{files}}` を使わない step も飛ばす。何もしないと、main への直接コミット、署名のない push、形の合わないコミットメッセージが、エラーなしで通る。

- 飛ぶと困る builtin は、`builtins.pkl` の `generatedFileSteps` に名前を足す。`allow_generated = true` が付き、生成ファイルも調べる。使う側が足せるので、プリセットから外した builtin も入れる。`fix` のある step は、生成ファイルも書き換える
- `steps/` の自作の step は、ファイルに `allow_generated = true` を書く。プリセットなしで使う人も `skip_generated` を有効にできるため
- 秘密情報の step と `check_added_large_files` は、hk が `allow_generated = true` にしている
- `hk test` は印を見ない。`tests/generated.bats` で確かめる
- 印を付けないファイルの動きは変わらない。使う側は、`hk.pkl` に `skip_generated = false` と書けば止められる

### 自作の step

hk の builtin にない step は、`steps/` に 1 つのツールを 1 つのファイルで置く。別のリポジトリや package には分けない。
プリセットを使わない人も、`steps/<name>.pkl` だけを読んで使える。

```pkl
amends "package://github.com/jdx/hk/releases/download/v2.19.0/hk@2.19.0#/Config.pkl"

import "hk:/git/github.com/hituzi-no-sippo/hk-config@<tag>/steps/<name>.pkl" as custom

steps {
  ["<name>"] = custom.<name>
}
```

- hk の package の URL は、`steps/` でも `presets.pkl` と同じ版にする。使う側が `amends` する `Config.pkl` と版が違うと、`Expected value of type Step | Group` で失敗する。`package://` と `hk:/Config.pkl` を混ぜても失敗する
- step の名前は、builtin と同じにしない。hk に同じ builtin が入ったら、`steps/` のファイルを消して builtin に替える。同じ名前があると `tests/run.sh` が失敗する
- スクリプトや既定の設定ファイルは、`.pkl` の中に書く。`hk:/git` は `.pkl` のファイルしか配らない
- プリセットに入れるかは step ごとに決める。入れるなら `groups/<種類>.pkl` から読む (「種類ごとのファイル」)。`shuck` と `shuck_format` は、`shellcheck` と `shfmt` に重なるので入れない

### 形式ごとのフォーマッタ

1 つの形式は 1 つのツールだけで整形する。2 つのツールが同じファイルを書き換えると、片方の結果をもう片方の `hk check` が失敗とみなすため。

| 形式                                         | step                  |
| -------------------------------------------- | --------------------- |
| YAML                                         | `ryl_format`          |
| Markdown の中の YAML                         | `ryl_markdown_format` |
| Markdown の本文                              | `rumdl`               |
| TOML                                         | `tombi_format`        |
| mise の設定 (`mise.toml` など)               | `mise`                |
| JavaScript、TypeScript、JSON、CSS、HTML など | `oxfmt`               |

- Vite+ を使うリポジトリでは、`oxfmt` の代わりに `vp_check` が整形する
- `oxfmt` と `vp_check` は YAML、TOML、Markdown も整形できるので、`groups/javascript.pkl` の `otherFormats` で外す。ほかのフォーマッタに任せる形式を増やしたら、ここにも足す
- lockfile は、どのフォーマッタも書き換えない。`group.pkl` の `lockfiles` を `exclude` に入れる
- YAML、TOML、lockfile は、`fix_smart_quotes` と `trailing_whitespace` の対象からも外す。文字列の中の曲がった引用符 (U+201C など) や行末の空白を書き換え、値を変えるか、読めないファイルにするため。値でない所の行末の空白は、`ryl_format` と `tombi_format` が消す。この 2 つが整形しない `Cargo.toml` と、`mise.toml` のコメントには残る
  - 外すのは、拡張子が `.yaml`、`.yml`、`.toml` のファイルと `lockfiles`。`.clang-format`、`CITATION.cff`、`Pipfile` のような名前の YAML と TOML は、今も書き換える
  - `fix_smart_quotes` は、JSON、JavaScript、Markdown の中の YAML などでは、今も文字列の中の曲がった引用符を `"` に替え、読めないファイルにすることがある。使用者がこのまま残すと決めた (2026-12-27)
- フォーマッタを足す、対象を変えるときは、`tests/conditions.bats` の `one step formats each file` にファイルを足す
- `Cargo.toml` は、どの step も整形しない。`tombi` は、TOML 1.1 でしか読めない形に書き換えるため
- 字下げの幅は、フォーマッタの設定で決める。`ryl` と `tombi` は `.editorconfig` を読まないので、YAML と TOML は `editorconfig_checker` の対象から外している。lockfile も、書くツールが字下げを決めるので外している

### Vite+ を使うリポジトリ

ルートの `package.json` に `"vite-plus"` のキーがあれば、`oxfmt`、`ox_lint`、`tsc` の代わりに `vp_check` を動かす。`vp check` は、Vite+ が持つ版の oxfmt と oxlint で、フォーマット、リント、型をまとめて調べる。

- 下のパッケージの `package.json` にだけ `vite-plus` があるときは、切り替えない。Vite+ の設定はルートに置くものなので
- 型を調べるのは、`vite.config.ts` の `typeAware` と `typeCheck` が有効なときだけ。`tsc` も動かないので、無効なら型は調べられない
- `pre-commit` と `pre-push` では、渡したファイルの型だけを調べる。変えた型を使うほかのファイルの誤りは、`hk check --all` で見つかる。`tsc` の step は、いつもプロジェクト全体を調べる
- `vp_check` は、`oxfmt` の step が整形しない `.svelte` と `.astro` も整形する
- `vp` は PATH から探す。hk は `node_modules/.bin` を PATH に足さない

### hook ごとの step

`presets.pkl` は 5 つの hook をすべて書き、`helpers.hookSteps` で hook ごとに要らない step を抜く。抜く step の名前は、`helpers.pkl` の `skippedSteps` に書く。

| hook           | 抜く step                                                                                        |
| -------------- | ------------------------------------------------------------------------------------------------ |
| `check`、`fix` | `no_commit_to_branch` (main で実行すると必ず失敗するため) と `signed_commits`                    |
| `pre-commit`   | `networkSteps`、`signed_commits`、`betterleaks` のほかに秘密情報を調べる step (時間がかかるため) |
| `pre-push`     | `networkSteps` と `no_commit_to_branch`                                                          |
| `commit-msg`   | コミットメッセージを調べる step のほか全部。ほかの 4 つの hook はその逆                          |

- 外のサイトが止まると失敗する step を足したら、`networkSteps` に名前を足す。push が止まると `HK=0` で抜けることになり、秘密情報の検査も飛ぶため
  - `bundle_audit`、`cargo_deny`、`kubeconform` は、ドキュメントとソースコードを読んで入れた。ネットワークなしで動かして確かめてはいない
  - ネットワークなしでも動かせるなら、代わりに `offlineEnv` に環境変数を足す。`pre-commit` と `pre-push` だけに渡る
  - lockfile を直す `gh_actions_lock`、`aqua_update_checksum`、`uv_lock`、`gomod_tidy` は例外で、どの hook でも抜かない。対象のファイルを変えたときだけ動くため
- `networkSteps` を変えたら、`tests/plan.bats` の `network_steps` も同じ名前にする。helpers.pkl にだけ足した名前は、テストが確かめない
- 使う側がほかの hook (`post-merge` など) を足すときも、`module.steps` をそのまま渡さず `helpers.hookSteps("post-merge", module.steps)` を渡す。そのまま渡すと、コミットメッセージを調べる step も動く。`skippedSteps` にない hook は、`check` と同じ step を抜く
- hook から Group を消さず、空の Group を残す。hk は、`check`、`fix`、`pre-commit` に同じ名前のキーがないと、トップレベルの `steps` から足すので、消すと抜いた step が全部戻る
- step を作り直す (`(step) { ... }`) のは、変える step だけにする。pklr では遅く、全部の step を hook ごとに作り直すと、`hk.pkl` の評価が 1 秒から 15 秒に延びた

### 秘密情報を調べる step

`betterleaks`、`kingfisher`、`trufflehog` は、見つけた値をログに出さない。public のリポジトリの CI のログは誰でも読めるため。
hk の builtin は、値か、値と同じ行の残りか、コミットメッセージを出すので、`builtins.pkl` の `steps` が、場所だけを出すコマンドに替える。

コマンドを替えるときは、`argv = f(super.argv)` のように、`super.argv` をその場で読む。`local` に入れると、使う側が書いた `config` や `extra_args` を hk が黙って捨てる。`pkl eval` は正しい結果を出すので、`hk check` で確かめる。

この 3 つと `detect_private_key` の `types` は、`builtins.pkl` の `anyFile` (`text` と `binary`) にする。hk 2.19.0 は、秘密鍵のように `-----BEGIN` で始まるファイルをバイナリとみなすので、builtin の `types = List("text")` では調べない ([hk の Issue 2149](https://github.com/jdx/hk/issues/2149))。

- 先頭 8KB に NUL があるファイル (ほとんどの画像など) は、`allow_binary = false` が外すので、増えない。増えるのは証明書、公開鍵、NUL のない小さい圧縮ファイルなど。証明書と公開鍵 119 個で `kingfisher` が約 2 秒延びた
- `types` を `null` にしない。hk は、`types` も `glob` もない step を、対象のファイルがなくても動かす。画像だけのコミットで、ツールが引数のないエラーで失敗する
- `hk test` は `types` を見ない。`tests/secrets.bats` で確かめる

`check`、`fix`、`pre-commit` ではファイルの中身を調べる。`pre-push` では `helpers.pkl` の `forHook` が `scan = "commits"` に替え、push するコミットを 1 つずつ調べる。後のコミットで消した秘密情報も、履歴に残って push されるため。

調べる範囲の始まりは hk が決める。push 先のブランチが remote にあれば、そのブランチの今のコミット。なければ、今いるブランチと同じ名前の remote のブランチか、`origin/HEAD` が指すブランチ。

- `origin/HEAD` がなく、手元に `main` があると、hk は手元の `main` を始まりにする。手元の `main` にだけあるコミットを調べずに push することになるので、3 つの step は直し方を出して失敗する。`git init` で作ったリポジトリには `origin/HEAD` がないので、`git remote set-head origin -a` で作る
- remote にブランチが 1 つもない最初の push では、全部のコミットを調べる。`origin` を別の空のリポジトリに替えたときは、先に `git fetch --prune origin` を実行する。前の remote の `origin/main` が手元に残っていると、hk はそこまでのコミットを調べない
- `--from-ref` と `--to-ref` を両方渡すと、`origin/HEAD` がなくても動く
- 2 つ以上のブランチやタグを一緒に push すると、範囲が 1 つに決まらず失敗する。1 つずつ push する
- 履歴が途中で切れた clone (`fetch-depth: 1` など) では、範囲の始まりがないと失敗する
- 使う側が step に書いた `glob` や `exclude` は、`pre-push` では使わない。足して消したファイルは変更したファイルに入らず、hk が step を飛ばすため

3 つのツールは見る所が違うので、1 つを除外すると見逃しが増える。

- 普通のコミットで足した秘密情報:
  3 つとも見つける
- マージコミットの中で足した秘密情報:
  `kingfisher` だけが見つける
- コミットメッセージに書いた秘密情報:
  `trufflehog` だけが見つける
- 注釈付きタグのメッセージに書いた秘密情報:
  どのツールも見つけない

`trufflehog` はリポジトリの clone を調べる。clone の中では `origin/main` が手元の `main` を指すので、範囲を SHA にして渡す。範囲を読めなくても成功で終わるので、`--fail-on-scan-errors` を付ける。どのブランチにもないコミットの push は、秘密情報がなくても `unable to resolve commit` で失敗するので、ブランチを作ってから push する。

- `betterleaks` と `trufflehog` は JSON で受け、`jq` でファイル、行、ルールか検出器の名前、コミットだけを出す。`betterleaks` は 2.x が要る。使う側のリポジトリでも `jq` が要る
- `kingfisher` はルールのコンパイルに約 14 秒かかり、2 回目からキャッシュを使う。ほかの人が置き換えられる場所 (group が書けるホームの下など) のキャッシュは使わないので、`/var/tmp/kingfisher-rule-cache-<uid>` に置く。CI やコンテナでほかの場所に残すときは、`KF_RULE_CACHE_DIR` で指す

### 署名を調べる step

`signed_commits` (`steps/signed_commits.pkl`) は、push するコミットに署名のないものが 1 つでもあれば push を止め、署名し直すコマンドを出す。push する ref が要るので、`pre-push` だけで動く。プリセットなしで使うときは、トップレベルの `steps` ではなく、`hooks` の `pre-push` に書く。

- 調べるのは署名があるかどうかだけ。正しい鍵かは調べない。ほかの人や GitHub の鍵は手元にないことがあるため。注釈付きタグの署名も調べない
- push する ref は、git が hook の標準入力に渡す一覧 (`hook_stdin`) から読む。`{{to_ref}}` では、2 つ目からのブランチを見逃す。`requires_ref_range` は、複数のブランチの push を調べずに止める
- 調べる範囲は、手元が知っている remote のブランチ (`refs/remotes/`) のどれにもないコミット。秘密情報を調べる step と違い、`origin/HEAD` がなくてもよい。CI ではコミットがもう remote にあるので、何も調べずに通る
- 署名し直すコマンドには `git filter-branch` を使う。`git rebase --rebase-merges` はマージをやり直すので、マージコミットで手で直した中身が、エラーもなく消える
  - remote にあるコミットと、署名のない最初のコミットより前のコミットは書き換えない
  - 並んだ枝にある署名済みのコミットも署名し直す。ほかの人の署名は、自分の署名に替わる。同じコミットを持つ、push していない手元のブランチは、古いコミットを指したまま残る
  - 複数のブランチは 1 本のコマンドで書き換える。ブランチごとに分けると、共通のコミットが別々に作り直される
  - 書き換える前のコミットは、次に実行するまで `refs/original/` に残る
- 更新する ref がない push (`Everything up-to-date`) でも、git は hook を動かす。hk は `to_ref` を `HEAD` にするので、`hook_args` で見分けて通す
- 署名を使わないリポジトリでは、`helpers.preset(new { step = List("signed_commits") })` で除外する
- テストの `create_repo` は、テスト用の SSH の鍵でコミットに署名する。署名のたびに値が変わる ECDSA の鍵を使う。Ed25519 では、署名し直しても同じコミットになり、テストが気づけない。`git commit-tree` で作ったコミットには署名が付かない

### コミットメッセージの step

`groups/commit-msg.pkl` の step は、`{{commit_msg_file}}` をツールに直接渡さない。エディタで書いたメッセージには、git が後で消す `#` の行と、`git commit -v` の差分が残っているため。`checkMessage` が、git が保存する形にしてシェルの変数 `message` に入れる。
ファイルのパスは、コマンドの文字列に埋めずに引数で渡す。hk はパスをクォートしないので、埋めるとシェルがパスの中の `$` を展開する。

- git が作るメッセージ (`Merge`、`fixup!`、`Revert "`、`Reapply "` など) は、どちらの step も調べない
- `cocogitto_commit_msg`:
  Conventional Commits にない型は、使う側の `cog.toml` で認める。このリポジトリの `cog.toml` は `deps` を認める
- `harper_commit_message`:
  `harper` と同じく、`.harper-dictionary.txt` があるときだけ動く。件名の型 (`perf:` など) と `Signed-off-by:` のような行は落とし、`harper` と同じく Markdown として渡す

`cog` 7.0.0 は、git の設定に `user.name` と `user.email` がないと異常終了する ([cocogitto の Issue 577](https://github.com/cocogitto/cocogitto/issues/577))。`GIT_AUTHOR_NAME` のような環境変数、`GIT_CONFIG_GLOBAL`、`git -c` は読まない。
step は、仮の名前とメールアドレスを書いた一時的なリポジトリに `cog.toml` を写し、その中で `cog` を動かすので、使う側の設定では異常終了しない。
このリポジトリは git のディレクトリの中に作る。`/tmp` に作ると、aqua と mise が使う側のツールの設定を見つけられない。`git worktree add` で作った作業ツリーでは、元のリポジトリの設定の `cog` が動く。
`cog` を直接動かすときは、先に両方を設定する。わざと異常終了させて確かめない。使用者の画面にクラッシュの通知が出るため。テストでは偽の `cog` を使う。
コミットが止まることを確かめるテストでは、step の名前ではなくツールのエラーの文を見る。step の名前は、ツールが異常終了したときにも出るため。

### 有効な step の一覧

`enabled-steps.txt` は、有効な step の名前、対象のファイル、対象から外すファイル (`exclude`)、呼ぶコマンドの一覧。hk を上げて増えた builtin と、対象が変わった step を、差分で見つけるために置く。
`[!]` の付いた step は、使う側のすべてのリポジトリで動き、hk と git のほかにツールが要る。

手で直さない。`helpers.pkl` を変えたり hk を上げたりして `hk check` の `enabled_steps` が失敗したら、次で書き直す。

```bash
hk fix --all --step enabled_steps
```
