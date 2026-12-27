# Bedrock で Anthropic のモデル（Haiku 5.5）が呼べなかった件

- 関連: #36（ローカルから Bedrock を呼べるようにする）
- 状態: **5.5 世代は未解決（AWS Support に問い合わせ中）。4.5 / 4.6 世代の Claude は、利用目的フォーム（FTU フォーム）を出したら使えるようになった**（2026-12-27 時点）

## やろうとしたこと

ローカルの Python（boto3）から、Bedrock の Converse API で `jp.anthropic.claude-haiku-5-5` を呼び、日本語の返事をもらう。
スクリプトは `backend/spike/hello_bedrock.py`。

## 起きたこと

1 回目の呼び出し:

```
AccessDeniedException: Your account is currently being verified. Verification normally takes less than 2 hours.
Until your account is verified, you may not have access to this operation. If you are still receiving this message
after more than 2 hours, please let us know by writing to aws-verification@amazon.com.
```

しばらく後の 2 回目以降:

```
AccessDeniedException: anthropic.claude-haiku-5-5 is not available for this account. You can explore other
available models on Amazon Bedrock. For additional access options, contact AWS Sales at
https://aws.amazon.com/contact-us/sales-support/
```

同じ `AccessDeniedException` でも、メッセージで理由がまったく違う。

## たどった道筋

| # | 仮説 | 確認方法 | 結果 |
|---|---|---|---|
| 1 | 認証情報が無効 | `aws sts get-caller-identity` | ✅ IAM ユーザー `my-dev` として通っている |
| 2 | モデル ID がそのリージョンにない | `aws bedrock list-inference-profiles --region ap-northeast-1` | ✅ `jp.anthropic.claude-haiku-5-5` が `ACTIVE` |
| 3 | Anthropic の申請（FTU フォーム）が必要 | AWS ドキュメント | ❌ 外れ。Opus 4.7 より後のモデルは FTU フォーム不要 |
| 4 | 新規アカウントの審査中 | — | ❌ 外れ。アカウントは 1 年以上前に作成。1 回目のエラーはその後解消した |
| 5 | IAM の権限不足（初回呼び出しで走る Marketplace の購読に `aws-marketplace:*` が必要） | `list-attached-user-policies` → `list-groups-for-user` | ❌ たぶん外れ。ユーザー直付けは `IAMUserChangePassword` だけだが、グループ `admin` 経由で権限がある |
| 6 | モデルの使用可否のどこかが欠けている | `aws bedrock get-foundation-model-availability --model-id anthropic.claude-haiku-5-5` | ✅ **当たり。** `agreementAvailability` だけが `NOT_AVAILABLE`（他の 3 項目は `AUTHORIZED` / `AVAILABLE`） |
| 7 | Marketplace の契約を結べば直る | `list-foundation-model-agreement-offers` → `create-foundation-model-agreement` | 契約は `PENDING` → 約 30 秒で `AVAILABLE`。**しかし呼び出しはまだ同じエラー** |
| 8 | 反映待ち | 3 分待って再実行 | ❌ まだ同じエラー |
| 9 | `jp.` プロファイルの振り分け先（大阪）の契約がない | `get-inference-profile` と、大阪リージョンでの `get-foundation-model-availability` | ❌ 外れ。プロファイルは東京・大阪のモデルを束ねており、大阪側も 4 項目すべて揃っていた |
| 10 | アカウント全体の推論がまだ保留されている | 同じスクリプトで、モデル ID だけ `jp.amazon.nova-2-lite-v1:0`（AWS 自身のモデル。Marketplace を通らない）に差し替えて実行 | ❌ 外れ。**Nova は正常に返事が来た。** 問題は Anthropic のモデル（Marketplace の契約）側に限られる |
| 11 | 日数がたてば反映される | 2026-12-27 に再実行 | ❌ 外れ。9 日たっても同じエラー |
| 12 | Haiku 5.5 だけの問題 | Sonnet 5.5・Opus 5.5 を 1 回ずつ呼ぶ | ❌ 外れ。どちらも同じエラー |
| 13 | Anthropic のモデル全体が止められている | Haiku 4.5・Sonnet 4.6・Opus 4.6 を 1 回ずつ呼ぶ | ❌ 外れ。**3 つとも正常に返事が来た。** 呼べないのは新しい世代だけ |
| 14 | 4.5 / 4.6 世代は、何もしなくても使える | 同じ日にもう一度呼ぶ | ❌ 外れ。3 つとも `Model use case details have not been submitted for this account` で拒否された。最初の 1 回だけ通った理由は不明 |
| 15 | FTU フォームを出せば使える | コンソールのモデルカタログ（Claude Haiku 4.5）から提出し、2 分おきに呼ぶ | ✅ **当たり。** 数分で反映され、Haiku 4.5 が 6 回続けて成功。Sonnet 4.6・Opus 4.6 も成功 |

## 原因と解決

**5.5 世代は未解決。4.5 / 4.6 世代の Claude は、FTU フォームを出せば使える。** `hello_bedrock.py` は Haiku 4.5 に切り替えて確認した（その後、品質を優先して Sonnet 4.6 に変更）。

2026-12-27 に東京リージョンから呼んだ結果（FTU フォームの提出前。4.5 / 4.6 世代は、この後フォームを求められるようになった）:

| モデル | 呼び出し | 直後の `agreementAvailability` |
|---|---|---|
| Haiku 5.5 | ❌ `not available for this account` | `AVAILABLE`（手動で契約済み） |
| Sonnet 5.5 / Opus 5.5 | ❌ 同じ | `NOT_AVAILABLE` |
| Haiku 4.5 / Sonnet 4.6 / Opus 4.6 | ✅ | `NOT_AVAILABLE` |

分かっていること:

- 手元の環境・認証・IAM は正常（同じスクリプトの形で、モデルによって結果が分かれる）
- 契約の有無は原因ではなさそう（契約済みの Haiku 5.5 が呼べず、未契約と表示されるモデルが呼べた）

推測（AWS の公式な説明は未確認）:

- 新しい世代のモデルは、アカウントごとに利用が絞られている。ほぼ同じ事例の GitHub Issue に、AWS の営業から「アカウントの履歴と利用額に基づいて少しずつ提供している」と返答があった、という報告がある

次にやること:

- AWS Support（アカウントと請求）に、制限の有無と、使うための条件を問い合わせた（2026-12-27）。返事が来たら追記する

## 学んだこと

### Bedrock で Anthropic のモデルを使うとは

- サーバーレスのモデルは、今はデフォルトで全部有効。以前あった「モデルアクセスのリクエスト」画面は不要になった
- Anthropic は AWS から見るとサードパーティーなので、**初回の呼び出しで、裏で AWS Marketplace の購読（従量課金の契約）が自動で結ばれる**。普段は意識しない
- モデルが使えるかは、`get-foundation-model-availability` で 4 項目に分けて確認できる

| 項目 | 意味 |
|---|---|
| `regionAvailability` | そのリージョンで提供されているか |
| `authorizationStatus` | アカウントとして使う許可があるか（FTU フォームなど） |
| `entitlementAvailability` | 使う権利があるか |
| `agreementAvailability` | Marketplace の契約が成立しているか（`PENDING` / `ERROR` なら理由が入ることがある） |

この 4 項目は、**実際に呼べるかどうかの保証にはならない**。全部揃っていても呼べないモデルと、`agreementAvailability` が `NOT_AVAILABLE` でも呼べるモデルがあった。確かめるには、短い文で 1 回呼ぶのが確実。

### 料金の構造（オファーの `rateCard` から）

- 固定費なし、トークン数に応じた従量課金のみ
- 出力は入力の 5 倍。だから `maxTokens` で上限を付ける
- キャッシュ読み込みは入力の 1/10。同じ前置きを使い回すと安い
- 長いコンテキストは 5 倍
- `jp.`（国内に留める）は `global.` より 1 割高い

### 推論プロファイル

- `jp.anthropic.claude-haiku-5-5` はモデルそのものではなく、推論プロファイルの ID
- `jp.` は日本国内（東京・大阪）に、`global.` は世界中にリクエストを振り分ける
- 中身は複数リージョンのモデル（`anthropic.claude-haiku-5-5`）の束
- `bedrock` は管理用（一覧など）、`bedrock-runtime` は推論用で、クライアントが別

### SigV4（AWS の API の署名）

1. 正規リクエストを作る（メソッド・パス・クエリ・ヘッダー・ボディのハッシュを、決まった書式で並べる）
2. 署名する文字列を作る（アルゴリズム、時刻、スコープ `日付/リージョン/サービス/aws4_request`、正規リクエストのハッシュ）
3. シークレットキーから HMAC を連鎖させて、署名用の鍵を派生させる（`"AWS4"+シークレット` → 日付 → リージョン → サービス → `aws4_request`）
4. `HMAC-SHA256(派生した鍵, 署名する文字列)` が署名
5. アクセスキー ID と署名を送る。**シークレットそのものは送らない**
6. サーバーは同じ計算をして一致を確かめる。時刻が 5 分以上ずれていれば拒否（リプレイ対策）

- 認証（誰か）は SigV4、認可（してよいか）は IAM ポリシー
- `sts get-caller-identity` は権限なしで呼べるので、認証の確認に便利

### 署名付き URL（presigned URL）

- SigV4 の署名を、`Authorization` ヘッダーではなく URL のクエリ文字列に入れたもの
- URL を知っている人なら誰でも使える（Bearer トークン）。ただし、対象のファイル・操作・期限・署名者の権限に限られ、改ざんすると署名が合わない
- 機密のファイルの URL はログやチャットに貼らない
- MeetLens では、VTT をブラウザから S3 に直接アップロードさせるのに使える（PUT 用の URL を短い期限で発行する）

### IAM の権限が付く経路

1. ユーザーに直接アタッチした管理ポリシー
2. ユーザーに直接書いたインラインポリシー
3. 所属する IAM グループのポリシー

1 だけ見て「権限がない」と判断しないこと。

### boto3

- `boto3.client("bedrock-runtime")` は、サービスごとの窓口になるオブジェクトを作る
  - リモートプロキシ（遠くの Bedrock の代理）
  - ファサード（認証情報の探索・検査・エンドポイントの決定・シリアライズ・署名・リトライ・例外化を隠す）
  - `boto3.client()` 自体はファクトリー。クラス（`botocore.client.BedrockRuntime`）も、botocore 内の API 定義の JSON から実行時に組み立てられる
- だから `client` は「API を 1 対 1 で呼ぶ薄い層」で、キー名は `modelId` のように API そのまま
- 渡すのは Python の dict で、JSON への変換は boto3 がする（dict と JSON は見た目が似ているだけで別物）

### Windows の Python の文字化け

- 出力先がターミナルでないとき（パイプなど）、Windows の Python は既定の文字コード（cp932 = Shift_JIS）で書き出すので、UTF-8 として読むと化ける
- `PYTHONIOENCODING=utf-8` を付けて実行すると直る

### FTU フォーム（利用目的の申請）

- Opus 4.7 より後のモデルは不要だが、**4.5 / 4.6 世代では必要**。モデルの世代で条件が違う
- アカウントにつき 1 回でよい。内容は Anthropic にも共有される
- 提出済みかは `aws bedrock get-use-case-for-model-access` で確認できる

### 1 回の成功で「動いた」と決めない

最初の 1 回だけ成功し、しばらくして呼ぶと拒否された。権限や契約のように後から反映されるものは、間隔を空けて何度か確かめる。

### 切り分けは、近いものから順に比べる

最初に比べた Nova は会社が違うので、「Anthropic 側の問題」までしか絞れなかった。同じ Anthropic の別の世代を試して、初めて「新しい世代だけ」と分かった。条件を 1 つだけ変えて比べると、早く絞り込める。

## 参考

- [Request access to models（AWS 公式）](https://docs.aws.amazon.com/bedrock/latest/userguide/model-access.html)
- [Troubleshooting Amazon Bedrock API Error Codes（AWS 公式）](https://docs.aws.amazon.com/bedrock/latest/userguide/troubleshooting-api-error-codes.html)
- [Amazon Bedrock の呼び出しで AWS Marketplace のエラーが発生するときの対処方法（クラスメソッド）](https://dev.classmethod.jp/articles/tsnote-bedrock-marketplace-error-solution/)
- [Operation not allowed: what to check when Amazon Bedrock rejects every model on a new AWS account（AWS Builder Center）](https://builder.aws.com/content/3Ja2R6SM7Ed6S6qYV93iuL3wGvn/operation-not-allowed-what-to-check-when-amazon-bedrock-rejects-every-model-on-a-new-aws-account)
- [Claude 5 on Amazon Bedrock — every entitlement says yes, the runtime says no（同じ事例の GitHub Issue）](https://github.com/systemaccounting/gradienterp/issues/14)
