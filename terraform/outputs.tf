output "customer_table_name" { value = aws_dynamodb_table.customers.name }
output "lambda_arn" { value = aws_lambda_function.customer_lookup.arn }
output "contact_flow_id" { value = aws_connect_contact_flow.inbound_ivr.contact_flow_id }
output "contact_flow_arn" { value = aws_connect_contact_flow.inbound_ivr.arn }
