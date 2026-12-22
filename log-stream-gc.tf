terraform {
  # 1.11 is the floor for lambda-utils, which uses write-only arguments.
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.37"
    }
  }

  backend "s3" {
    bucket = "jluszcz-tf-state"
    key    = "log-stream-gc"
    region = "us-east-2"

    # S3-native locking; no DynamoDB table required.
    use_lockfile = true
  }
}

# Sourced from environment variables named TF_VAR_${VAR_NAME}
variable "aws_region" {}

provider "aws" {
  region = var.aws_region
}

data "aws_caller_identity" "current" {}

// Run daily. Deliberately a rate() rather than a cron(): the run lands at an
// arbitrary wall-clock time (24h after rule creation), which keeps it out of
// the top-of-the-hour bursts that every cron-scheduled job piles into.
resource "aws_cloudwatch_event_rule" "schedule" {
  name                = "log-stream-gc-schedule"
  schedule_expression = "rate(1 day)"
}

resource "aws_cloudwatch_event_target" "schedule_target" {
  rule = aws_cloudwatch_event_rule.schedule.name
  arn  = module.lambda.function_arn
}

resource "aws_lambda_permission" "cw_execution" {
  statement_id  = "LogStreamGC-AllowExecutionFromCloudWatch"
  action        = "lambda:InvokeFunction"
  function_name = module.lambda.function_arn
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.schedule.arn
}

data "aws_iam_policy_document" "logs" {
  statement {
    actions   = ["logs:Describe*", "logs:DeleteLogStream"]
    resources = ["arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:*"]
  }
}

resource "aws_iam_policy" "logs" {
  name   = "log-stream-gc.logs.${var.aws_region}"
  policy = data.aws_iam_policy_document.logs.json
}

resource "aws_iam_role_policy_attachment" "logs" {
  role       = module.lambda.role_name
  policy_arn = aws_iam_policy.logs.arn
}

module "lambda" {
  source = "git::https://github.com/jluszcz/lambda-utils.git?ref=v1.3.0"

  name              = "log-stream-gc"
  description       = "Clean up older log streams"
  github_repository = "jluszcz/LogStreamGC"
  regional          = true
  # A full-region pass paginates every log group, then every stream in every
  # group, before issuing deletes. 5s was not a realistic budget for that.
  timeout     = 900
  memory_size = 512
}

moved {
  from = aws_lambda_function.log_stream_gc
  to   = module.lambda.aws_lambda_function.this
}

moved {
  from = aws_cloudwatch_log_group.log_group
  to   = module.lambda.aws_cloudwatch_log_group.this
}

moved {
  from = aws_iam_role.role
  to   = module.lambda.aws_iam_role.lambda
}

moved {
  from = aws_iam_role_policy_attachment.basic_execution_role_attachment
  to   = module.lambda.aws_iam_role_policy_attachment.basic_execution
}

moved {
  from = aws_iam_policy.github_deploy
  to   = module.lambda.aws_iam_policy.github_deploy
}

moved {
  from = aws_iam_role.github_deploy
  to   = module.lambda.aws_iam_role.github_deploy
}

moved {
  from = aws_iam_role_policy_attachment.github_deploy
  to   = module.lambda.aws_iam_role_policy_attachment.github_deploy
}
