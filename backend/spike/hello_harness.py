# ローカルから AgentCore の Harness を呼ぶ最小のスクリプト（#53）
import uuid

import boto3

REGION = "ap-northeast-1"
HARNESS_NAME = "meetlens_dev"

# 1. Harness を探す
# ARN にはアカウント ID が入るので直接書かず、名前から調べる
control = boto3.client("bedrock-agentcore-control", region_name=REGION)
harnesses = control.list_harnesses()["harnesses"]
for harness in harnesses:
    if harness["harnessName"] == HARNESS_NAME:
        harness_arn = harness["arn"]
        break

# 2. 質問を送る
# モデルや指示文、上限は Harness 側に設定済みなので、ここでは書かない
client = boto3.client("bedrock-agentcore", region_name=REGION)
response = client.invoke_harness(
    harnessArn=harness_arn,
    # 会話の ID（33 文字以上）。同じ ID で呼ぶと、会話の続きになる
    runtimeSessionId=str(uuid.uuid4()),
    messages=[
        {
            "role": "user",
            "content": [{"text": "こんにちは。あなたは誰ですか？一言で答えてください。"}],
        }
    ],
)

# 3. 返事を表示する
# 返事は一度に返らず、細かいイベントに分かれて順番に届く
for event in response["stream"]:
    if "contentBlockDelta" in event:
        print(event["contentBlockDelta"]["delta"].get("text", ""), end="", flush=True)
    elif "messageStop" in event:
        print("\n--- 終わった理由:", event["messageStop"]["stopReason"])
    elif "metadata" in event:
        print("--- トークン数:", event["metadata"]["usage"])
    elif "runtimeClientError" in event:
        print("\nエラー:", event["runtimeClientError"]["message"])
