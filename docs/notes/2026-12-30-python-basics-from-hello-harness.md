# hello_harness.py で学んだ Python の書き方

- 関連: #53（AgentCore: 最小の Harness を作り、Python から呼び出す）
- 状態: 学んだことのまとめ。つまずいたエラーの記録ではないので、見出しは「学んだこと」を中心にする

## やろうとしたこと

`backend/spike/hello_harness.py` を、「Harness を探す → 質問を送る → 返事を表示する」の 3 つに分けて書き、1 行ずつ理解する。

## 学んだこと

### 辞書から値を取り出す

辞書は「項目名: 値」の組。

```python
h = {"harnessName": "meetlens_dev", "arn": "arn:...222"}

h["arn"]              # "arn:...222"
h["text"]             # 項目がないので KeyError で止まる
h.get("text", "")     # 項目がなければ "" を返す
"arn" in h            # True（その項目があるか）
```

`[ ]` は 2 つの役目がある。`x = [1, 2, 3]` はリストを作る。`h["arn"]` は中身を取り出す。

### 繰り返し

```python
for harness in harnesses:                       # 1 つずつ取り出して harness に入れる
    if harness["harnessName"] == HARNESS_NAME:
        harness_arn = harness["arn"]
        break                                   # for をやめる
print(harness_arn)                              # 字下げがないので for の外
```

- `:` の次の行から字下げした部分が、`for` や `if` の中身
- `for` の中で作った変数は、外でも使える。ただし一度も作られなければ `NameError`
- `break` は繰り返しそのものを終える。`continue` は今回の残りを飛ばして、次の 1 つに進む
- どちらも `for` と `while` の中だけで使う

```python
for n in [1, 2, 3]:
    if n == 2:
        continue
    print(n)          # 1 と 3 が表示される（break なら 1 だけ）
```

### 条件に合う最初の 1 つを取る（next）

上の `for` は、1 行でも書ける。

```python
harness_arn = next(h["arn"] for h in harnesses if h["harnessName"] == HARNESS_NAME)
```

- `h["arn"] for h in harnesses if ...`: 条件に合うものの `arn` を、順番に取り出せるようにする
- `next(...)`: そこから次の 1 つを取り出す
- 1 行に新しいことが重なるので、今回は `for` の版にした

### 関数とメソッド

- 関数は `名前( )`: `print(...)`、`next(...)`、`str(...)`
- メソッドは `何か.名前( )`: `control.list_harnesses()`。「何か」が持っている機能

### print の引数

表示したいものは `,` でいくつでも渡せる。`名前=値` で渡すのは、表示の仕方の設定。

```python
print("トークン数:", 60)          # トークン数: 60（間に空白が入る）
print("トークン数:" + 60)         # 文字と数字は + でつなげないので TypeError
print("会議の", end="")           # 最後に改行しない
print("改善", flush=True)         # ためずに、すぐ画面に出す
```

`print` の文字は、いったんメモリにたまってから、まとめて画面に出ることがある。普段は改行で出るが、`end=""` で改行をなくすと、最後まで出てこないことがある。`flush=True` で、届いた分からすぐに出る。

### uuid

ほぼ重ならないランダムな ID（36 文字）を作る。会話の ID に使った。

```python
import uuid

uuid.uuid4()        # UUID('3f2b8c1e-...')
str(uuid.uuid4())   # '3f2b8c1e-...'（文字にする）
```

### 少しずつ届く返事を読む

`response["stream"]` を `for` で回すと、届いた順にイベントを 1 つずつ取り出せる。イベントは辞書で、項目名が種類を表す。

```python
{"contentBlockDelta": {"delta": {"text": "会議の"}}}    # 返事の切れ端
{"messageStop": {"stopReason": "end_turn"}}             # 終わった理由
{"metadata": {"usage": {"inputTokens": 67}}}            # トークン数
```

### messages の role

`role` は「リクエストを送った人」ではなく、**その発言が誰のものか**。リクエストを送るのは、いつもこちら側。

モデルは前のやり取りを覚えていないので、直接呼ぶときは、前にもらった返事も `assistant` と印を付けて毎回送り直す。Harness は、同じ会話の ID で呼べば続きとして扱うので、今回の質問（`user`）だけを送ればよい（公式ドキュメントの説明。まだ試していない）。今の設定は記憶が無効で、microVM も 60 秒で消えるので、間が空くと忘れる可能性がある。

## 参考

- [組み込み関数（Python 公式）](https://docs.python.org/ja/3/library/functions.html)
- [制御構造（Python 公式チュートリアル）](https://docs.python.org/ja/3/tutorial/controlflow.html)
- [uuid（Python 公式）](https://docs.python.org/ja/3/library/uuid.html)
