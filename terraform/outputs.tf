output "customer_table_name" {
  description = "DynamoDB customer lookup table."
  value       = aws_dynamodb_table.customers.name
}

output "lambda_arn" {
  description = "Customer lookup Lambda ARN."
  value       = aws_lambda_function.customer_lookup.arn
}

output "inbound_flow_id" {
  description = "ID of the inbound flow - assign the phone number to this flow."
  value       = aws_connect_contact_flow.inbound.contact_flow_id
}

output "inbound_flow_arn" {
  value = aws_connect_contact_flow.inbound.arn
}

output "customer_queue_flow_arn" {
  value = aws_connect_contact_flow.customer_queue.arn
}

output "customer_hold_flow_arn" {
  value = aws_connect_contact_flow.customer_hold.arn
}

output "post_contact_survey_flow_arn" {
  value = aws_connect_contact_flow.post_contact_survey.arn
}

output "connect_lambda_function_names" {
  description = "Live Right Lambda functions managed by Terraform."
  value       = { for k, f in aws_lambda_function.connect : k => f.function_name }
}

output "callback_table_name" {
  value = data.aws_dynamodb_table.callback_numbers.name
}
