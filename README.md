# hk-config

[hk](https://hk.jdx.dev) (Git の hook でリンタやフォーマッタを動かすツール) の設定を、いくつものリポジトリで使い回すためのプリセット。
使う側は数行の `hk.pkl` を書くだけで、hk に付いている検査 (builtin) の多くと、自作の検査を使える。

hk は、1 つの検査や整形を step と呼ぶ。プリセットは、step を `yaml` や `python` のような種類 (group) に分けている。

## 使い始める

### 1. ツールを入れる

プリセットはツールを入れない。どのリポジトリでも、次のツールが要る。[aqua](https://aquaproj.github.io) を使うなら、`aqua.yaml` に貼る。

```yaml
registries:
  - type: standard
    ref: v4.610.0
packages:
  - name: jdx/hk@v2.19.0
  - name: apple/pkl@0.33.2
  - name: betterleaks/betterleaks@v2.0.3
  - name: cocogitto/cocogitto@7.0.0
  - name: crate-ci/typos@v1.52.2
  - name: editorconfig-checker/editorconfig-checker@v4.1.0
  - name: google/keep-sorted@v0.12.0
  - name: jqlang/jq@jq-1.8.2
  - name: lycheeverse/lychee@lychee-v0.24.2
  - name: mongodb/kingfisher@v2.25.0
  - name: owenlamont/ryl@v0.31.0
  - name: trufflesecurity/trufflehog@v3.101.0
```

- hk は 2.19.0 以上が要る。2.17.0 より前の hk は `hk:/git` を読めず、`Import not found: <リポジトリ>/hk:/git/...` で失敗する
- pkl は 0.33.1 以上が要る。0.32.1 では、除外を書いた `hk.pkl` の検査が `Cannot tell which parent to amend` で失敗する
- betterleaks は 2.x が要る。`jq` は、`betterleaks` と `trufflehog` の step が使う

PATH の先頭にある版を、使うリポジトリの中で `hk --version` と `pkl --version` で確かめる。mise などで入れた別の版が先に見つかることがあり、場所は `which -a hk pkl` で分かる。

ほかのツールは、調べるファイルがあるときだけ要る。例えば、Markdown があれば `rumdl`、TOML があれば `tombi` が要る。
テストで使っている版は、[リリースノート](https://github.com/hituzi-no-sippo/hk-config/releases)、`imports/`、`mise.toml` にある。

`oxfmt` は、mise の `npm:oxfmt` で入れる。aqua の oxfmt (0.79.0 と 0.84.0 で確かめた) は `--stdin-filepath` を使えず、`hk fix` が失敗する。

### 2. hk.pkl を書く

2 つの URL は同じタグにする。

```pkl
amends "hk:/git/github.com/hituzi-no-sippo/hk-config@v0.1.0/presets.pkl"

import "hk:/git/github.com/hituzi-no-sippo/hk-config@v0.1.0/helpers.pkl"

steps = helpers.preset(new {})
```

`hk.pkl` に `local steps` という名前の変数を作らない。hook の中に `steps = steps` と書くと、変数ではなく hook 自身の `steps` を指し、何も動かないまま成功する ([risu729/repo-checks の Issue 124](https://github.com/risu729/repo-checks/issues/124))。

コミットに署名しないリポジトリでは、`signed_commits` を除外する。書き方は「[step を除外する](#step-を除外する)」にある。

### 3. 足りないツールと誤りを直す

```bash
hk validate
hk check --all --no-fail-fast
hk fix --all
```

`--no-fail-fast` を付けると、失敗しても止まらないので、足りないツールを一度に見られる。
`kingfisher` の step は、最初の 1 回だけ約 14 秒かかる。
文書だけのリポジトリに後から入れるときも、手順は同じ。要るツールは、手順 1 の一覧と、Markdown を調べる `rumdl`。

### 4. 最初のコミットをしてから hook を入れる

`no_commit_to_branch` の step が、main への直接のコミットを止める。先に hook を入れると、新しいリポジトリの最初のコミットもできない。

```bash
git add --all
git commit --message "chore: add hk"
hk install
```

すでにコミットのあるリポジトリでは、ブランチを作ってからコミットする。

### 5. push した後に origin/HEAD を作る

秘密情報を調べる step は、remote にまだないコミットを `origin/HEAD` から決める。`git clone` は `origin/HEAD` を作るが、`git init` は作らない。
`git init` で作ったリポジトリでは、最初の push の後に 1 回だけ実行する。

```bash
git remote set-head origin -a
```

## 設定を変える

### step を除外する

step か group の名前を渡す。知らない名前を渡すと、`Unknown step name(s)` か `Unknown group name(s)` で失敗する。

```pkl
steps =
  helpers.preset(new {
    step = List("signed_commits", "arbitre")
    group = List("ruby")
  })
```

- step と group の名前と、step が調べるファイルは、[enabled-steps.txt](enabled-steps.txt) にある
- 1 つの形式は 1 つの step だけが整形する。`yaml` や `toml` の group を除外すると、その形式は整形されない
- `typos` は、`hk.pkl` に書いた `arbitre` や `sherif` も誤りとみなす。`_typos.toml` の `[default.extend-words]` に、`arbitre = "arbitre"` のように書いて認める
- 除外によっては、`hk validate` が約 2.5 秒から約 7 秒に延びる (hk のキャッシュがないとき)

### step を上書きする、足す

プリセットは、step を hk の 4 つの Group にまとめて渡す。上書きするときは、step が入っている Group の名前を key にする。

| key                      | 入っている group                    |
| ------------------------ | ----------------------------------- |
| `helpers.gitGroup`       | `git`                               |
| `helpers.textGroup`      | `text` と `spelling`                |
| `helpers.commitMsgGroup` | `commit-msg`                        |
| `helpers.mainGroup`      | ほかの全部 (`yaml`、`python` など)  |

次の例は、`lychee` の対象を変え、プリセットが外した builtin の `actionlint` と、新しい step を足す。

```pkl
amends "hk:/git/github.com/hituzi-no-sippo/hk-config@v0.1.0/presets.pkl"

import "hk:/git/github.com/hituzi-no-sippo/hk-config@v0.1.0/helpers.pkl"
import "package://github.com/jdx/hk/releases/download/v2.19.0/hk@2.19.0#/Config.pkl"

steps = (helpers.preset(new {})) {
  [helpers.mainGroup] {
    steps {
      ["lychee"] {
        exclude = helpers.catalog["links"]["lychee"].exclude + List("docs/archive/**")
      }
      ["actionlint"] = helpers.builtins["actionlint"]
      ["unit_test"] = new Config.Step {
        glob = "**/*.ts"
        check = "npm test"
      }
    }
  }
}
```

- key を間違えると、コマンドのない step が増えるだけで、上書きは効かない。`hk validate` は `has no check, fix, ...` の警告を出すが、成功で終わる
- `exclude` を上書きすると、既定の除外 (lockfile や、ほかのフォーマッタの形式) が消える。残すときは、例のように `helpers.catalog["<group>"]["<step>"].exclude` に足す
- builtin は `helpers.builtins` から取る。`hk:/Builtins.pkl` を直接読むと、型のエラーになる
- step か Group を足すときは、`new Config.Step { ... }` か `new Config.Group { ... }` と型を書く。省くと、hk では動いても `pkl` の step が失敗する。型を省いて `depends = "<名前>"` と文字列で書くと、hk も失敗する
- `Config.pkl` は、例の URL のとおり、プリセットと同じ版の hk から読む

### hook を足す

プリセットにない hook には、`module.steps` ではなく `helpers.hookSteps` の結果を渡す。`module.steps` をそのまま渡すと、コミットメッセージを調べる step も動いて失敗する。

```pkl
hooks {
  ["post-merge"] {
    steps = helpers.hookSteps("post-merge", module.steps)
  }
}
```

### 置くと動きが変わるファイル

書いていない限り、リポジトリのルートに置く。全部の条件は、`enabled-steps.txt` の `when:` の行にある。

- `cog.toml`:
  コミットメッセージで認める型を足す。Conventional Commits にない `deps` などを使うときに要る。例は [cog.toml](cog.toml)
- `_typos.toml`:
  `typos` が誤りとみなす正しい語を認める
- `.ryl.toml`:
  YAML のリントの規則と字下げを決める。ないと、値の解釈が変わる書き方 (`yes`、`010`、キーの重複など) だけを調べる
- `.rumdl.toml`:
  Markdown の規則を決める。ないと、1 行の長さ (MD013) だけを調べない
- `.harper-dictionary.txt`:
  `harper` が、Markdown とコミットメッセージの英文を調べる。1 行に 1 語ずつ、認める語を書く
- `.vale.ini`、`.ls-lint.yml`:
  `vale` が文章を、`ls_lint` がファイルの名前を調べる
- `lychee.toml`、`.lycheeignore`:
  リンクの検査から外す URL を決める
- `flint.toml`:
  `lychee.toml` もあるときだけ、リンクの検査を `flint` を通して動かす。`FLINT_CONFIG_DIR` で別の場所に置いたものは見ない
- `.stylelintrc*` など stylelint の設定、`deny.toml`、`.sqlfluff`:
  `stylelint`、`cargo_deny`、`sql_fluff` が動く。サブディレクトリに置いてもよい
- `.gitattributes`:
  `linguist-generated` の印を付けたファイルは、整形とほとんどの検査から外れる。`hk.pkl` に `skip_generated = false` と書くと、外れない

`ryl` と `rumdl` の設定は、サブディレクトリにだけ置かない。設定がないときの動きが、設定を置いたディレクトリのファイルにも効く。

## hook ごとに動く step

- `hk check`、`hk fix`:
  `no_commit_to_branch`、`signed_commits`、コミットメッセージの step を除く全部
- `pre-commit`:
  外のサイトを使う step (`lychee`、`osv_scanner` など)、`signed_commits`、`kingfisher`、`trufflehog` も除く。`no_commit_to_branch` は動く
- `pre-push`:
  外のサイトを使う step と `no_commit_to_branch` を除く。秘密情報は、ファイルではなく push するコミットを調べる。`signed_commits` は、この hook だけで動く
- `commit-msg`:
  コミットメッセージの step だけ

`tombi` と `zizmor` は、`pre-commit` と `pre-push` ではオフラインで動く。hook で通っても、`hk check` と CI では失敗することがある。

hook ごとの除外は、step の名前で決まる。builtin を別の名前で足すと (`["kingfisher2"] = helpers.builtins["kingfisher"]`)、`pre-commit` でも動く。

main では、衝突を解いた後の cherry-pick や revert のコミットと、`git merge --squash` の後のコミットも、`no_commit_to_branch` が止める。ブランチを作ってからコミットする。`git merge` の衝突を解いたコミットは止めない。

## step ごとの注意

### 秘密情報 (betterleaks、kingfisher、trufflehog)

- 2 つ以上のブランチやタグを一緒に push すると失敗する。1 つずつ push する
- 履歴が途中で切れた clone では失敗する。CI の checkout には `fetch-depth: 0` を付ける
- `origin` を別の空のリポジトリに替えたら、push の前に `git fetch --prune origin` を実行する。しないと、前の remote にあったコミットを調べない
- 注釈付きタグのメッセージに書いた秘密情報は、どのツールも見つけない
- step に書いた `glob` と `exclude` は、`pre-push` では使わない
- `kingfisher` のキャッシュは `/var/tmp/kingfisher-rule-cache-<uid>` にある。CI やコンテナで残すときは、`KF_RULE_CACHE_DIR` で場所を指す

### 署名 (signed_commits)

push するコミットに署名のないものがあれば、push を止め、署名し直すコマンドを出す。正しい鍵かは調べない。

署名し直すコマンドは、作業ツリーに変更がない状態で、リポジトリのルートで実行する。並んだ枝にある署名済みのコミットも、自分の署名に替わる。タグは自分で作り直す。

### コミットメッセージ (cocogitto_commit_msg、harper_commit_message)

- git が作るメッセージ (マージ、`fixup!`、`Revert "` など) は調べない
- `harper_commit_message` は、辞書にない語で止まる。ツールの名前は `.harper-dictionary.txt` に足し、コードやファイルのパスはバッククォートで囲む
- `cog` 7.0.0 を自分で直接動かすときは、git の設定に `user.name` と `user.email` が要る。ないと異常終了する ([cocogitto の Issue 577](https://github.com/cocogitto/cocogitto/issues/577))。step から動くときは、なくてもよい

### 整形とスペル

- YAML は `ryl_format`、TOML は `tombi_format`、Markdown は `rumdl`、JavaScript や JSON などは `oxfmt` が整形する。YAML と TOML の字下げは、`.editorconfig` ではなく `ryl` と `tombi` の設定で決める
- `Cargo.toml` は、どの step も整形しない。`tombi` が、TOML 1.1 でしか読めない形に書き換えるため
- `typos` は直さずに失敗する。誤りが 1 つでもあると、`hk fix` は整形に進まない

### GitHub Actions

- `gh_actions_lock` は、ワークフローがあれば、`uses:` が 1 つもなくても `.github/workflows/actions.lock` を求める。`gh-actions-lock` で作る
- `gh_actions_lock` は、外部の action を使う `./` のローカル action があると、`hk fix` でも失敗する。`./` を `$/` に書き換えるか、step を除外する
- `gh_actions_lock` の fix は、初めて固定するワークフローの `@v4` や `@<SHA>` を、`@v4.4.0` のような完全なタグに書き換える。書き換えたタグを認める ghalint 1.6.0 以上が要る
- `arbitre` は、ワークフローに `timeout-minutes`、`permissions:`、`concurrency:` がないと失敗する

### Vite+

ルートの `package.json` に `vite-plus` のキーがあると、`oxfmt`、`ox_lint`、`tsc` の代わりに `vp_check` が動く。

- `vp` は PATH から探すので、mise の `npm:vite-plus` で入れる (aqua-registry v4.610.0 にはない)
- `vp config` は git の `core.hooksPath` を変え、hk の hook を動かなくする。`vp hooks disable` で戻す
- 型を調べるのは、`vite.config.ts` の `typeAware` と `typeCheck` が有効なときだけ
- `pre-commit` と `pre-push` は、変えたファイルの型だけを調べる。変えた型を使うほかのファイルの誤りは、CI の `hk check --all` で見つける

### ほかの step

- `lychee` は、ソースコードの中の URL も調べる。`http://localhost` や変数を含む URL は失敗するので、`lychee.toml` か `.lycheeignore` で外す
- `ty` は、仮想環境がないと、外部パッケージの import を `import-not-found` で失敗にする。CI では先に `uv sync` などを実行する
- `hadolint` は、警告だけでも失敗する (apt の版を固定していない DL3008 など)
- `gh_actions_lock` と `lychee_extended` (`flint`) は、ログイン済みの `gh` の認証で GitHub を呼ぶことがある。`lychee_extended` は、`GITHUB_TOKEN` があればそちらを使う

## CI で動かす

このリポジトリの [ci.yaml](.github/workflows/ci.yaml) が例になる。

- `lychee` は、マージの条件にしない別のジョブで動かす。外のサイトの障害で、関係のない PR が止まるため

- `hk check` はファイルだけを調べるので、PR のコミットの秘密情報は `hk run pre-push --from-ref origin/main --to-ref HEAD --step betterleaks --step kingfisher --step trufflehog` で調べる。除外した step があれば、`--step` も消す

## 自作の step だけを使う

プリセットを使わずに、`steps/` の step だけを読める。hk の `Config.pkl` は、次の URL から読む。版が違うと `Expected value of type Step | Group` で失敗する。

```pkl
amends "package://github.com/jdx/hk/releases/download/v2.19.0/hk@2.19.0#/Config.pkl"

import "hk:/git/github.com/hituzi-no-sippo/hk-config@v0.1.0/steps/shuck.pkl" as custom

steps {
  ["shuck"] = custom.shuck
}
```

- `shuck`、`shuck_format` (`steps/shuck.pkl`):
  シェルスクリプトのリントと整形。プリセットには入っていない。[shuck](https://github.com/ewhauser/shuck) が要る
- `signed_commits` (`steps/signed_commits.pkl`):
  push する ref が要るので、トップレベルの `steps` ではなく、`hooks { ["pre-push"] { steps { ["signed_commits"] = custom.signed_commits } } }` と書く

## テストしていない step

次は hk の設定のまま入れているが、ツールを動かして確かめていない。

- group:
  `ansible`、`asciidoc`、`astro`、`bazel`、`c-cpp`、`clojure`、`dotenv`、`dotnet`、`elixir`、`go`、`herb`、`java`、`just`、`kotlin`、`kubernetes`、`lua`、`nix`、`openapi`、`php`、`protobuf`、`renovate`、`rst`、`rust`、`snakemake`、`sql`、`swift`、`terraform`、`typst`、`xml` と、hk を上げて増えた step が入る `ungrouped`
- `ruby` の step:
  `brakeman`、`bundle_audit`、`fasterer`、`reek`、`sorbet`

一覧の元は [tests/scope.pkl](tests/scope.pkl) の `untestedGroups` と `stepsWithoutTests`。このリポジトリを変えるときは、[AGENTS.md](AGENTS.md) を読む。
