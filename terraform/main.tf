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
      Effect = "Allow",
      Principal = { Service = "lambda.amazonaws.com" },
      Action = "sts:AssumeRole"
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
        Effect = "Allow",
        Action = ["dynamodb:GetItem"],
        Resource = [aws_dynamodb_table.customers.arn]
      },
      {
        Effect = "Allow",
        Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"],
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

resource "aws_connect_contact_flow" "inbound_ivr" {
  instance_id = var.connect_instance_id
  name        = "Portfolio-Inbound-IVR-${upper(var.environment)}"
  description = "Portfolio DTMF IVR: 1 Sales, 2 Support"
  type        = "CONTACT_FLOW"
  content = templatefile("${path.module}/../contact-flows/inbound/main-inbound-flow.json", {
    lambda_arn       = aws_lambda_function.customer_lookup.arn
    sales_queue_arn  = var.sales_queue_arn
    support_queue_arn = var.support_queue_arn
  })
}
