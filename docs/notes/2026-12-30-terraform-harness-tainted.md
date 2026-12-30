# Terraform で Harness を作ったら、できているのにエラーになった件

- 関連: #53（AgentCore: 最小の Harness を作り、Python から呼び出す）
- 状態: **解決**（2026-12-30）。ただし、直したコードで一から作ってもエラーにならないかは未確認

## やろうとしたこと

Terraform（AWS プロバイダー 6.75.0）の `aws_bedrockagentcore_harness` で、最小の Harness を作る。
コードは `infra/terraform/agentcore.tf`。

## 起きたこと

`plan` は「1 つ追加」で問題なし。`apply` は約 4 分待ったあと、エラーで終わった。

```
Error: Provider produced inconsistent result after apply

.environment[0].agentcore_runtime_environment[0].lifecycle_configuration[0].max_lifetime:
was null, but now cty.NumberIntVal(28800).

.environment[0].agentcore_runtime_environment[0].network_configuration: block
count changed from 0 to 1.

This is a bug in the provider, which should be reported in the provider's own
issue tracker.
```

## たどった道筋

| # | 確かめたこと | 方法 | 結果 |
|---|---|---|---|
| 1 | Harness は AWS にできているか | `get_harness` | ✅ `READY`。設定も書いたとおり |
| 2 | state にどう記録されたか | `terraform.tfstate` を見る | `"status": "tainted"` が付いていた |
| 3 | このまま `apply` するとどうなるか | `terraform plan` | ❌ `is tainted, so must be replaced`。問題のない Harness を消して作り直す計画だった |
| 4 | 2 項目を書き足して `untaint` すれば直るか | `terraform untaint` → `terraform plan` | ✅ `No changes` |

## 原因と解決

**原因**: プロバイダーの不具合。`environment` には待機時間（60 秒）だけを書いたが、AWS は残りを既定値で埋めて返した。プロバイダーがこれを「計画と結果が違う」と判定した。

| 項目 | 計画 | 結果 |
|---|---|---|
| `max_lifetime` | 空 | 28800 |
| `network_configuration` | 0 個 | 1 個（`PUBLIC`） |

本来は、計画の時点で `(known after apply)`（作ってみないと分からない）としておくべき項目だった。

**解決**:

1. 既定値と同じ値を、コードにも書く

   ```hcl
   lifecycle_configuration {
     idle_runtime_session_timeout = 60
     max_lifetime                 = 28800
   }
   network_configuration {
     network_mode = "PUBLIC"
   }
   ```

2. `terraform untaint aws_bedrockagentcore_harness.main` で印を外す（state だけが変わり、AWS は変わらない）
3. `terraform plan` で `No changes` を確かめる

## 学んだこと

### tainted

「作り始めたが、最後まで無事に終わったと確認できなかった」という印。次の `apply` で、消してから作り直される。

- 付く: 作成の途中や直後にエラーになったとき。`terraform taint` で自分で付けたとき
- 付かない: 何も作られずに失敗したとき。作成済みのものの変更に失敗したとき
- 実物を自分で確かめて、問題がないと言えるときだけ `untaint` する。言えないときは作り直す

**`apply` がエラーでも、AWS には実物ができていることがある。** 慌てて `apply` し直さず、実物・state・`plan` の順に見る。

### state

- コードの `resource` と、AWS の実物を結び付ける対応表。中身は人が読める JSON
- `(sensitive value)` と隠れる値も、state にはそのまま入る。だから Git に入れない
- 手で書き換えず、`terraform state list` / `state show` / `untaint` などのコマンドを使う
- なくすと、Terraform は自分が作ったことを忘れる（AWS の実物は残る）
- `destroy` の対象は、その state に載っているもの全部。dev と prod を同じ state にすると、まとめて消える。今は共通なので、本格的に構築するときに S3 に移して分ける

### プロバイダーの版とロックファイル

- プロバイダーは、Terraform が AWS の API を呼ぶための部品。`aws_...` という書き方は、これが提供している
- `~> 6.67` は「6.67 以上、7.0 未満」
- `.terraform.lock.hcl` に、実際に選ばれた版（6.75.0）が記録される。コミットしておくと、いつ `init` しても同じ版になる
- 範囲を変えて、ロックファイルの版が合わなくなったら `terraform init -upgrade`

### 書く順番は関係ない

- フォルダ内の `.tf` を全部読んでから、参照をたどって作る順番を決める。消すときは逆順
- 参照に表れない依存は `depends_on` で書く。Harness が参照するのはロールの ARN だけなので、「権限の取り付けも先」と明示した
- 慣習は、参照されるものを先に、`data` はそれを使う `resource` の直前に書く

### すべてを明示的に書く必要はない

意図があるものだけを書き、残りは既定値に任せる。書くのは、既定値から変えたいもの、変わると困るもの、費用や安全に関わるもの。今回の 2 項目は例外なので、理由をコメントに残した。

### plan と apply

- `plan` は比べて表示するだけ。`+` は追加、`~` は変更、`-` は削除。`-` がないかを必ず見る
- `plan -out=ファイル名` で保存して `apply` に渡すと、見たとおりの内容だけが実行される
- `plan` で分からないこともある（今回のエラーがそう）
- PowerShell では `"-var-file=dev.tfvars"` のように引用符で囲む

## 参考

- [aws_bedrockagentcore_harness（Terraform Registry）](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/bedrockagentcore_harness)
- [terraform untaint（HashiCorp 公式）](https://developer.hashicorp.com/terraform/cli/commands/untaint)
- [Dependency Lock File（HashiCorp 公式）](https://developer.hashicorp.com/terraform/language/files/dependency-lock)
- [Style Guide（HashiCorp 公式）](https://developer.hashicorp.com/terraform/language/style)
