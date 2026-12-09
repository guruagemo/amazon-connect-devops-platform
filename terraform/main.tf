provider "aws" {
  region = var.aws_region
  default_tags {
    tags = {
      Application = "amazon-connect-devops-platform"
      Environment = var.environment
      ManagedBy   = "Terraform"
    }
  }
}

resource "aws_dynamodb_table" "customers" {
  name         = "connect-${var.environment}-customer-lookup"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "phone_number"

  attribute {
    name = "phone_number"
    type = "S"
  }

  point_in_time_recovery { enabled = var.environment == "prod" }
  server_side_encryption { enabled = true }
}

data "archive_file" "customer_lookup" {
  type        = "zip"
  source_file = "${path.module}/../lambda/customer-lookup/handler.py"
  output_path = "${path.module}/customer-lookup.zip"
}

resource "aws_iam_role" "lambda_role" {
  name = "connect-${var.environment}-customer-lookup-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [{
      Effect    = "Allow",
      Principal = { Service = "lambda.amazonaws.com" },
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "lambda_policy" {
  name = "connect-${var.environment}-customer-lookup-policy"
  role = aws_iam_role.lambda_role.id
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect   = "Allow",
        Action   = ["dynamodb:GetItem"],
        Resource = [aws_dynamodb_table.customers.arn]
      },
      {
        Effect   = "Allow",
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
        Resource = ["arn:aws:logs:${var.aws_region}:*:log-group:/aws/lambda/connect-${var.environment}-customer-lookup:*"]
      }
    ]
  })
}

resource "aws_lambda_function" "customer_lookup" {
  function_name    = "connect-${var.environment}-customer-lookup"
  role             = aws_iam_role.lambda_role.arn
  handler          = "handler.lambda_handler"
  runtime          = "python3.12"
  filename         = data.archive_file.customer_lookup.output_path
  source_code_hash = data.archive_file.customer_lookup.output_base64sha256
  timeout          = 5
  memory_size      = 128

  environment {
    variables = { CUSTOMER_TABLE = aws_dynamodb_table.customers.name }
  }
}

data "aws_connect_instance" "target" {
  instance_id = var.connect_instance_id
}

resource "aws_lambda_permission" "allow_connect" {
  statement_id  = "AllowAmazonConnectInvoke-${var.environment}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.customer_lookup.function_name
  principal     = "connect.amazonaws.com"
  source_arn    = data.aws_connect_instance.target.arn
}

resource "aws_connect_lambda_function_association" "customer_lookup" {
  instance_id  = var.connect_instance_id
  function_arn = aws_lambda_function.customer_lookup.arn
  depends_on   = [aws_lambda_permission.allow_connect]
}

# ---------------------------------------------------------------------------
# Live Right Community contact flows
#
# Each flow is stored as Flow language JSON in contact-flows/ with ${...}
# placeholders. templatefile() injects this environment's ARNs, so the same
# source deploys to DEV, TEST and PROD. Flows referenced by the inbound flow
# (queue, hold, survey) are created first; Terraform orders them automatically
# because the inbound flow uses their ARNs.
# ---------------------------------------------------------------------------
locals {
  flow_dir  = "${path.module}/../contact-flows"
  env_label = upper(var.environment)
}

resource "aws_connect_contact_flow" "customer_queue" {
  instance_id = var.connect_instance_id
  name        = "LiveRight-CustomerQueue-${local.env_label}"
  description = "Customer queue flow: queue message, hold prompt and callback offer (managed by Terraform)"
  type        = "CUSTOMER_QUEUE"
  content = templatefile("${local.flow_dir}/customer-queue/liveright-customer-queue.json", {
    front_desk_queue_arn      = var.front_desk_queue_arn
    customer_queue_prompt_arn = var.customer_queue_prompt_arn
  })
}

resource "aws_connect_contact_flow" "customer_hold" {
  instance_id = var.connect_instance_id
  name        = "LiveRight-CustomerHold-${local.env_label}"
  description = "Customer hold flow: queue-specific hold message (managed by Terraform)"
  type        = "CUSTOMER_HOLD"
  content = templatefile("${local.flow_dir}/customer-hold/live-right-community-customer-hold.json", {
    customer_queue_prompt_arn = var.customer_queue_prompt_arn
  })
}

resource "aws_connect_contact_flow" "post_contact_survey" {
  instance_id = var.connect_instance_id
  name        = "LiveRight-PostContactSurvey-${local.env_label}"
  description = "Five-question post-contact CSAT survey (managed by Terraform)"
  type        = "CONTACT_FLOW"
  content     = templatefile("${local.flow_dir}/post-contact/post-contact-customer-survey.json", {})
}

resource "aws_connect_contact_flow" "inbound" {
  instance_id = var.connect_instance_id
  name        = "LiveRight-Inbound-${local.env_label}"
  description = "Live Right Community inbound IVR: residents, future residents, front desk (managed by Terraform)"
  type        = "CONTACT_FLOW"
  # The flow can only reference Lambdas associated with the instance
  depends_on = [aws_connect_lambda_function_association.connect]

  content = templatefile("${local.flow_dir}/inbound/live-right-community-inbound.json", {
    leasing_queue_arn                   = var.leasing_queue_arn
    maintenance_queue_arn               = var.maintenance_queue_arn
    front_desk_queue_arn                = var.front_desk_queue_arn
    get_available_apartments_lambda_arn = aws_lambda_function.connect["get_available_apartments"].arn
    check_eligibility_lambda_arn        = aws_lambda_function.connect["check_callback_eligibility"].arn
    wisdom_assistant_arn                = var.wisdom_assistant_arn
    customer_queue_flow_arn             = aws_connect_contact_flow.customer_queue.arn
    customer_hold_flow_arn              = aws_connect_contact_flow.customer_hold.arn
    post_contact_survey_flow_arn        = aws_connect_contact_flow.post_contact_survey.arn
  })
}
