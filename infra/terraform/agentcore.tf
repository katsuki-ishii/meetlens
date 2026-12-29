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
