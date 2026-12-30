# AgentCore の最小の Harness を作り、Python から呼んだ

- 関連: #53（AgentCore: 最小の Harness を作り、Python から呼び出す）
- 状態: **解決**（2026-12-30）

## やろうとしたこと

道具も記憶もない最小の Harness を東京リージョンに作り、Python（boto3）から呼んで返事をもらう。
そのうえで、モデルを直接呼ぶ場合と何が違うのかをつかむ。

- 作る: `infra/terraform/agentcore.tf`（IAM ロール、権限、Harness）
- 呼ぶ: `backend/spike/hello_harness.py`

## 起きたこと

Harness は作れて、返事も返ってきた。

```
会議の改善をお手伝いするアシスタントです。
--- 終わった理由: end_turn
--- トークン数: {'inputTokens': 67, 'outputTokens': 23, 'totalTokens': 90}
```

作るときに `terraform apply` が一度エラーになった。

## たどった道筋

| # | 考えたこと | 確認方法 | 結果 |
|---|---|---|---|
| 1 | boto3 で作る | — | 途中で変更。作る・消すの管理を任せられる Terraform にして、呼び出しだけ Python にした |
| 2 | 今の Terraform の設定で Harness を作れる | プロバイダーの公式ドキュメントと変更履歴 | ❌ 5 系には Harness がない。`~> 6.67` に上げた |
| 3 | `allowed_tools = []` で道具なしになる | 呼び出したときの入力トークン数 | ✅ 67 トークンだった。標準の道具が付くと約 3,000 増えるので、付いていない |
| 4 | 記憶を無効にすれば、記憶用のリソースは作られない | `list_memories` | ✅ 0 個 |

## 原因と解決

同じ質問（「あなたは誰ですか？」）を、2 つの方法で 2 回ずつ送って比べた。モデルはどちらも Sonnet 4.6。

| | モデルを直接（`hello_bedrock.py`） | Harness（`hello_harness.py`） |
|---|---|---|
| 返事 | 私は Claude です | 会議の改善をサポートするアシスタントです |
| 入力トークン | 31 | 67 |
| 時間 | 2.6 秒 / 2.2 秒 | 5.1 秒 / 5.1 秒 |

- **返事の違い**: Harness には指示文を設定してあるから
- **入力の差（36 トークン）**: 主に指示文の分だと考えられる
- **時間の差**: 新しい会話のたびに microVM を用意することと、質問の前に ARN を調べていることが理由だと思われる（内訳は測っていない）

質問 1 つに答えるだけなら、直接呼ぶほうが速くて単純。Harness の良さは、道具を使わせたときに出てくるはず。

## 学んだこと

### Harness とは

> 指示文や上限をまとめて持ち、実行環境も用意してくれるもの（自分の言葉）

これに加えて、**モデルが考えて道具を使う繰り返しを、代わりに回してくれる**のが中心の役目。

```
質問 → モデルが考える → 道具を使う → 結果を見てまた考える → … → 返事
        └────────── この繰り返しを Harness が回す ──────────┘
```

- モデルは文章を返すだけで、道具は動かせない。直接呼ぶ場合は、この繰り返しを自分で書く
- 今回は道具がないので 1 周で終わり、繰り返しはまだ見ていない
- Harness を作ると、裏で AgentCore Runtime が 1 つ作られる

### 設定しないと、広いほうに倒れる

| 設定 | 書かないと |
|---|---|
| `memory` | 記憶が自動で作られる |
| `allowed_tools` | 標準の道具が全部使える（シェルやファイル操作も） |
| `max_iterations` | 75 回まで繰り返す |
| `timeout_seconds` | 1 時間 |
| `idle_runtime_session_timeout` | 返事のあと、microVM が 15 分残る（その間もメモリ代がかかる） |

### ロールは 2 つのポリシーでできている

- **信頼ポリシー**: 誰がこのロールを使えるか。`aws:SourceAccount` の条件で、自分のアカウントの AgentCore だけにした（ほかの人の AgentCore がだまされて使うのを防ぐ）
- **権限ポリシー**: 使うと何ができるか
- 手元の `my-dev` の権限は「作る・呼ぶ」ため、ロールの権限は「Harness が AWS の中でモデルを呼ぶ」ため
- `jp.` の推論プロファイルは窓口なので、窓口と、振り分け先（東京・大阪）のモデルの両方に許可が要る

### モデルは Bedrock 以外も使える

- OpenAI・Gemini は専用の設定、Anthropic の API は LiteLLM を通して使える
- API キーは AgentCore Identity に預ける
- 同じ会話の途中でモデルを替えられる

### 費用（2026-12-30 時点）

- モデル: 8 回の呼び出し（直接呼んだ分も含む）で入力 398・出力 329 トークン。約 0.007 ドル（約 1 円）
- microVM: 5 回起動。使用量がまだ記録されておらず、かなり多めに見積もって約 7 円
- Harness は置いておくだけなら、実行の料金はかからない

### 消し方

- `terraform plan -destroy` で対象を確かめてから `terraform destroy`。対象は、その state に載っているものだけ
- ロググループ `/aws/bedrock-agentcore/runtimes/...` は AgentCore が自動で作るので、Terraform では消えない。手で消す

## 参考

- [Get started（Harness、AWS 公式）](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/harness-get-started.html)
- [Security and access controls（Harness、AWS 公式）](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/harness-security.html)
- [Tools（Harness、AWS 公式）](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/harness-tools.html)
- [Models and instructions（Harness、AWS 公式）](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/harness-models.html)
- [Amazon Bedrock AgentCore Pricing](https://aws.amazon.com/bedrock/agentcore/pricing/)
