# ---------------------------------------------------------------------------
# Live Right Community Lambda functions used by (or built for) the flows
#
#   Uses the existing callback table (var.callback_table_name, e.g. CallbackNumbers).
#
#   check_callback_eligibility  <- inbound flow, first step   (was CheckElgibilityCall)
#   get_available_apartments    <- inbound flow, option 2 > 1 (was Getavailableapartments)
#   write_callback_number       <- callback recording          (was WriteCallbackNumbertoDynamoDB)
#   update_callback_status      <- callback completion         (was updatecallbackdynamodb)
#
# One for_each block creates, for every function: a zip package, a dedicated
# least-privilege execution role, the function, Connect's invoke permission
# and the association with the Connect instance.
# ---------------------------------------------------------------------------

# Existing callback table (created outside Terraform; holds live data).
# Terraform only READS it here, so the pipeline can never modify or delete it.
# The plan fails early if the table does not exist in this account.
data "aws_dynamodb_table" "callback_numbers" {
  name = var.callback_table_name
}

locals {
  lambda_root        = "${path.module}/../lambda"
  callback_index_arn = "${data.aws_dynamodb_table.callback_numbers.arn}/index/*"

  connect_lambdas = {
    check_callback_eligibility = {
      function_name = "connect-${var.environment}-check-callback-eligibility"
      source_dir    = "check-callback-eligibility"
      description   = "Inbound flow: does the caller already have a PENDING callback?"
      environment = tomap({
        CALLBACK_TABLE = data.aws_dynamodb_table.callback_numbers.name
      })
      policy = jsonencode({
        Version = "2012-10-17"
        Statement = [{
          Effect   = "Allow"
          Action   = ["dynamodb:Query"]
          Resource = [local.callback_index_arn]
        }]
      })
    }

    get_available_apartments = {
      function_name = "connect-${var.environment}-get-available-apartments"
      source_dir    = "get-available-apartments"
      description   = "Inbound flow: read available apartments from the S3 CSV"
      environment = tomap({
        APARTMENT_DATA_BUCKET = var.apartment_data_bucket
        APARTMENT_DATA_KEY    = var.apartment_data_key
      })
      policy = jsonencode({
        Version = "2012-10-17"
        Statement = [{
          Effect   = "Allow"
          Action   = ["s3:GetObject"]
          Resource = ["arn:aws:s3:::${var.apartment_data_bucket}/${var.apartment_data_key}"]
        }]
      })
    }

    write_callback_number = {
      function_name = "connect-${var.environment}-write-callback-number"
      source_dir    = "write-callback-number"
      description   = "Record a PENDING callback for the caller"
      environment = tomap({
        CALLBACK_TABLE = data.aws_dynamodb_table.callback_numbers.name
      })
      policy = jsonencode({
        Version = "2012-10-17"
        Statement = [{
          Effect   = "Allow"
          Action   = ["dynamodb:PutItem"]
          Resource = [data.aws_dynamodb_table.callback_numbers.arn]
        }]
      })
    }

    update_callback_status = {
      function_name = "connect-${var.environment}-update-callback-status"
      source_dir    = "update-callback-status"
      description   = "Mark a callback COMPLETED when the outbound call connects"
      environment = tomap({
        CALLBACK_TABLE = data.aws_dynamodb_table.callback_numbers.name
      })
      policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
          {
            Effect   = "Allow"
            Action   = ["dynamodb:UpdateItem"]
            Resource = [data.aws_dynamodb_table.callback_numbers.arn]
          },
          {
            Effect   = "Allow"
            Action   = ["dynamodb:Query"]
            Resource = [local.callback_index_arn]
          }
        ]
      })
    }
  }
}

data "archive_file" "connect_lambda" {
  for_each = local.connect_lambdas

  type        = "zip"
  source_file = "${local.lambda_root}/${each.value.source_dir}/lambda_function.py"
  output_path = "${path.module}/${each.value.source_dir}.zip"
}

resource "aws_iam_role" "connect_lambda" {
  for_each = local.connect_lambdas

  name = "${each.value.function_name}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# What each function may do (data access)
resource "aws_iam_role_policy" "connect_lambda_access" {
  for_each = local.connect_lambdas

  name   = "data-access"
  role   = aws_iam_role.connect_lambda[each.key].id
  policy = each.value.policy
}

# Every function may write its own CloudWatch logs
resource "aws_iam_role_policy" "connect_lambda_logs" {
  for_each = local.connect_lambdas

  name = "cloudwatch-logs"
  role = aws_iam_role.connect_lambda[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = ["arn:aws:logs:${var.aws_region}:*:log-group:/aws/lambda/${each.value.function_name}:*"]
    }]
  })
}

resource "aws_lambda_function" "connect" {
  for_each = local.connect_lambdas

  function_name    = each.value.function_name
  description      = each.value.description
  role             = aws_iam_role.connect_lambda[each.key].arn
  runtime          = "python3.12"
  handler          = "lambda_function.lambda_handler"
  filename         = data.archive_file.connect_lambda[each.key].output_path
  source_code_hash = data.archive_file.connect_lambda[each.key].output_base64sha256
  timeout          = 5
  memory_size      = 128

  environment {
    variables = each.value.environment
  }
}

# Only this environment's Connect instance may invoke the functions
resource "aws_lambda_permission" "connect_invoke" {
  for_each = local.connect_lambdas

  statement_id  = "AllowConnectInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.connect[each.key].function_name
  principal     = "connect.amazonaws.com"
  source_arn    = data.aws_connect_instance.target.arn
}

# Make each function selectable and callable from flows in this instance
resource "aws_connect_lambda_function_association" "connect" {
  for_each = local.connect_lambdas

  instance_id  = var.connect_instance_id
  function_arn = aws_lambda_function.connect[each.key].arn

  depends_on = [aws_lambda_permission.connect_invoke]
}
