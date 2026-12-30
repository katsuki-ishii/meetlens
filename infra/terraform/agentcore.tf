# Harness が AWS の中で動くときに使うロール（#53）

# 今使っている AWS アカウントの情報（アカウント ID を直接書かないため）
data "aws_caller_identity" "current" {}

# 信頼ポリシー: 自分のアカウントの AgentCore だけが、このロールを使える
data "aws_iam_policy_document" "harness_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["bedrock-agentcore.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "harness" {
  name               = "meetlens-${var.environment}-harness"
  assume_role_policy = data.aws_iam_policy_document.harness_trust.json
}

# 権限ポリシー: このロールを使うと何ができるか
data "aws_iam_policy_document" "harness_permissions" {
  # Sonnet 4.6 の呼び出しだけを許す
  statement {
    sid     = "InvokeSonnet46"
    actions = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = [
      # 呼び出しの窓口（推論プロファイル）
      "arn:aws:bedrock:${var.aws_region}:${data.aws_caller_identity.current.account_id}:inference-profile/jp.anthropic.claude-sonnet-4-6",
      # 振り分け先のモデル本体（東京・大阪）
      "arn:aws:bedrock:ap-northeast-1::foundation-model/anthropic.claude-sonnet-4-6",
      "arn:aws:bedrock:ap-northeast-3::foundation-model/anthropic.claude-sonnet-4-6",
    ]
  }

  # Harness 本体のコンテナイメージを ECR Public から取得する
  statement {
    sid       = "PullHarnessImage"
    actions   = ["ecr-public:GetAuthorizationToken", "sts:GetServiceBearerToken"]
    resources = ["*"]
  }

  # ログ: AgentCore 用のロググループにだけ書き込む
  statement {
    sid = "WriteLogs"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:DescribeLogStreams",
      "logs:PutLogEvents",
    ]
    resources = ["arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/bedrock-agentcore/runtimes/*"]
  }

  # ロググループの一覧を見る
  statement {
    sid       = "ListLogGroups"
    actions   = ["logs:DescribeLogGroups"]
    resources = ["arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:*"]
  }

  # トレース: 処理の流れと時間を X-Ray に送る
  statement {
    sid = "WriteTraces"
    actions = [
      "xray:PutTraceSegments",
      "xray:PutTelemetryRecords",
      "xray:GetSamplingRules",
      "xray:GetSamplingTargets",
    ]
    resources = ["*"]
  }

  # メトリクス: bedrock-agentcore の名前空間にだけ書き込む
  statement {
    sid       = "WriteMetrics"
    actions   = ["cloudwatch:PutMetricData"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "cloudwatch:namespace"
      values   = ["bedrock-agentcore"]
    }
  }

  # エージェント自身の身元を示すトークンを受け取る
  statement {
    sid     = "GetWorkloadToken"
    actions = ["bedrock-agentcore:GetWorkloadAccessToken"]
    resources = [
      "arn:aws:bedrock-agentcore:${var.aws_region}:${data.aws_caller_identity.current.account_id}:workload-identity-directory/default",
      "arn:aws:bedrock-agentcore:${var.aws_region}:${data.aws_caller_identity.current.account_id}:workload-identity-directory/default/workload-identity/harness_meetlens_${var.environment}-*",
    ]
  }
}

# 上の権限を、ロールに取り付ける
resource "aws_iam_role_policy" "harness" {
  name   = "harness-permissions"
  role   = aws_iam_role.harness.id
  policy = data.aws_iam_policy_document.harness_permissions.json
}

# Harness 本体: モデル・指示・上限をまとめた設定
resource "aws_bedrockagentcore_harness" "main" {
  harness_name       = "meetlens_${var.environment}"
  execution_role_arn = aws_iam_role.harness.arn

  model {
    bedrock_model_config {
      model_id   = "jp.anthropic.claude-sonnet-4-6"
      max_tokens = 200
    }
  }

  system_prompt {
    text = "あなたは会議の改善を手伝うアシスタントです。日本語で簡潔に答えてください。"
  }

  # 道具と記憶は使わない
  allowed_tools = []
  memory {
    disabled {}
  }

  # 使いすぎを防ぐ上限
  max_iterations  = 3
  timeout_seconds = 60

  environment {
    agentcore_runtime_environment {
      # max_lifetime と network_configuration は既定値と同じ。
      # 省くと AWS プロバイダー 6.75.0 の不具合で apply がエラーになるため書いている
      lifecycle_configuration {
        idle_runtime_session_timeout = 60
        max_lifetime                 = 28800
      }
      network_configuration {
        network_mode = "PUBLIC"
      }
    }
  }

  # 権限が付いてから作る（ロールの参照だけでは、この順番が伝わらない）
  depends_on = [aws_iam_role_policy.harness]
}
