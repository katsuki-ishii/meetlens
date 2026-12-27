# MeetLens 技術スタック

参照: [MVP要件定義](requirements/mvp.md)

---

## 構成

| レイヤー | 技術 |
|---|---|
| フロントエンド | Vue 3 + TypeScript + Vuetify |
| バックエンド | Python Lambda |
| AI/LLM | Amazon Bedrock |
| 認証 | Amazon Cognito |
| データベース | Amazon DynamoDB |
| ファイルストレージ | Amazon S3 |
| IaC | SAM（サーバーレス部分）/ Terraform（基盤部分） |
| CI/CD | GitHub Actions |

---

## LLM（Bedrock）
- モデル: **Claude Sonnet 4.6**（推論プロファイル `jp.anthropic.claude-sonnet-4-6`。国内リージョンで処理）。まず性能の高いモデルで結果に意味があるかを確かめ、その後 Haiku で足りるかを比べる
- モデルIDは設定値にし、Haiku 4.5 や、使えるようになれば Haiku 5.5 等へ切り替えられるようにする（5.5 世代は、このアカウントではまだ呼べない: `docs/notes/2026-12-17-bedrock-anthropic-agreement.md`）
- コスト目安: 1時間の会議で1件あたり約38円（入力約2.2万・出力約1万トークンと仮定。Bedrock の `jp.` の単価 入力 $3.3・出力 $16.5 / 100万トークン、1ドル160円で試算。Haiku 4.5 なら約13円）。実際のトークン数は #37・#38 で確かめる
- VTTはタイムスタンプ等を除いて整形してからLLMに渡し、入力トークンを抑える
