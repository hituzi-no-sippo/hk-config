# リリース

main の最新のコミットにタグを打ち、GitHub Release を作る。使う側は、次の `<version>` にタグを書いてプリセットを読む。

```pkl
amends "hk:/git/github.com/hituzi-no-sippo/hk-config@<version>/presets.pkl"
```

## 版を決める

版は `v0.1.0` の形にする。使う側の `hk check` が新しく失敗しうる変更があるときは、真ん中の数を上げる。そうでないときは、最後の数を上げる。

## 手順

1. リリースノートの下書きを作る

   ```bash
   go-task release:notes VERSION=<version> > /tmp/release-notes.md
   ```

2. `/tmp/release-notes.md` を直す。`TODO` の行に書いてあることをして、その行を消す。次は下書きに出ないので、使う側に関わるなら書き足す
   - `mise.toml` に足したツール
   - 版だけを上げたツール

3. main の CI の `required` が通っていることを確かめ、リリースする

   ```bash
   go-task release VERSION=<version> NOTES=/tmp/release-notes.md
   ```

## go-task release がすること

`scripts/release.sh` が次の順に動く。どれかが失敗すると止まる。途中で止まったら、原因を直して同じコマンドをもう一度実行する。GitHub にタグがあれば、main に新しいコミットがあっても、そのタグのまま 4 から続ける。4 がプリセットの誤りで失敗したときは、直した次の版を出す。

1. `required` が、main の最新のコミットで通ったかを GitHub に聞く
2. 別のリポジトリから、そのコミットのプリセットを `hk validate` で読む。除外なしと除外つきの両方を試す
3. タグを作り、タグだけを push する
4. タグの指定で、2 と同じことを試す
5. GitHub Release を作る

## 出したタグを直したいとき

タグを付け直さず、直した次の版を出す。hk は一度読んだタグを手元に残し、読み直さない。付け直すと、使う人によって中身が違う。
