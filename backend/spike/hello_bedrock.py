# ローカルから Bedrock（Haiku 4.5）を Converse API で呼ぶ最小のスクリプト（#36）
import boto3

# 推論プロファイルの ID。`jp.` は日本国内（東京・大阪）にリクエストを振り分ける
# モデルを差し替えるときはここだけ変える
# Haiku 5.5 はこのアカウントではまだ呼べない（docs/notes/2026-12-17-bedrock-anthropic-agreement.md）
MODEL_ID = "jp.anthropic.claude-haiku-4-5-20251001-v1:0"

# `bedrock` は管理用（モデル一覧など）、`bedrock-runtime` は推論用（モデルを呼ぶ）
# 認証情報は ~/.aws の default（IAM ユーザー my-dev）が自動で使われ、SigV4 の署名も裏でしてくれる
client = boto3.client("bedrock-runtime", region_name="ap-northeast-1")

response = client.converse(
    modelId=MODEL_ID,
    # 会話の履歴。user と assistant を交互に積むとマルチターンになる
    messages=[
        {
            "role": "user",
            # content がリストなのは、テキスト・画像・ドキュメントを混ぜて送れる設計だから
            "content": [{"text": "こんにちは。あなたは誰ですか？一言で答えてください。"}],
        }
    ],
    # 出力の上限。出力トークンは入力より単価が高いので、想定外の長文でお金がかかるのを防ぐ
    inferenceConfig={"maxTokens": 200},
)

# 返事は送ったときと同じ形（role と content のリスト）で output.message に入っている
print(response["output"]["message"]["content"][0]["text"])

# 課金のもとになるトークン数
usage = response["usage"]
print(f"--- 入力 {usage['inputTokens']} トークン / 出力 {usage['outputTokens']} トークン")
{}