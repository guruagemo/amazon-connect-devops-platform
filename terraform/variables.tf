variable "aws_region" {
  description = "AWS region of the Amazon Connect instance."
  type        = string
}

variable "environment" {
  description = "Deployment environment: dev, test or prod."
  type        = string

  validation {
    condition     = contains(["dev", "test", "prod"], var.environment)
    error_message = "environment must be dev, test or prod."
  }
}

variable "connect_instance_id" {
  description = "Amazon Connect instance ID (UUID, not the full ARN)."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.connect_instance_id))
    error_message = "connect_instance_id must be the instance UUID, e.g. 9bf93c1c-ed71-430e-951e-a86cc00f744a."
  }
}

# ---------------------------------------------------------------------------
# Queues (must belong to the same Connect instance)
# ---------------------------------------------------------------------------
variable "leasing_queue_arn" {
  description = "ARN of the Leasing queue (future residents)."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:connect:[a-z0-9-]+:[0-9]{12}:instance/[0-9a-f-]{36}/queue/[0-9a-f-]{36}$", var.leasing_queue_arn))
    error_message = "leasing_queue_arn must be a Connect queue ARN (.../instance/<id>/queue/<id>)."
  }
}

variable "maintenance_queue_arn" {
  description = "ARN of the Maintenance queue (current residents, option 1)."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:connect:[a-z0-9-]+:[0-9]{12}:instance/[0-9a-f-]{36}/queue/[0-9a-f-]{36}$", var.maintenance_queue_arn))
    error_message = "maintenance_queue_arn must be a Connect queue ARN (.../instance/<id>/queue/<id>)."
  }
}

variable "front_desk_queue_arn" {
  description = "ARN of the Front Desk Operators queue (general inquiries, retries and callbacks)."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:connect:[a-z0-9-]+:[0-9]{12}:instance/[0-9a-f-]{36}/queue/[0-9a-f-]{36}$", var.front_desk_queue_arn))
    error_message = "front_desk_queue_arn must be a Connect queue ARN (.../instance/<id>/queue/<id>)."
  }
}

# ---------------------------------------------------------------------------
# Other instance resources referenced by the flows
# ---------------------------------------------------------------------------
variable "customer_queue_prompt_arn" {
  description = "ARN of the CustomerQueue.wav prompt used by the queue and hold flows."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:connect:[a-z0-9-]+:[0-9]{12}:instance/[0-9a-f-]{36}/prompt/[0-9a-f-]{36}$", var.customer_queue_prompt_arn))
    error_message = "customer_queue_prompt_arn must be a Connect prompt ARN (.../instance/<id>/prompt/<id>)."
  }
}

variable "wisdom_assistant_arn" {
  description = "ARN of the Amazon Connect AI assistant (Wisdom) used by the inbound flow."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:wisdom:[a-z0-9-]+:[0-9]{12}:assistant/[0-9a-f-]{36}$", var.wisdom_assistant_arn))
    error_message = "wisdom_assistant_arn must be an AI assistant ARN (arn:aws:wisdom:...:assistant/<id>)."
  }
}

# ---------------------------------------------------------------------------
# Apartment listings read by the get-available-apartments Lambda
# ---------------------------------------------------------------------------
variable "apartment_data_bucket" {
  description = "S3 bucket holding the apartment availability CSV."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.apartment_data_bucket))
    error_message = "apartment_data_bucket must be a valid S3 bucket name."
  }
}

variable "apartment_data_key" {
  description = "Object key of the apartment CSV (columns: Unit, bedrooms, price, available)."
  type        = string

  validation {
    condition     = length(trimspace(var.apartment_data_key)) > 0 && !startswith(var.apartment_data_key, "/")
    error_message = "apartment_data_key must be an object key such as 2026/04/apartmentdata.csv (no leading slash)."
  }
}

# ---------------------------------------------------------------------------
# Existing DynamoDB table used by the callback Lambdas
# ---------------------------------------------------------------------------
variable "callback_table_name" {
  description = "Name of the existing callback table (partition key ContactId, GSI CallbackNumber-index)."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]{3,255}$", var.callback_table_name))
    error_message = "callback_table_name must be a DynamoDB table name, e.g. CallbackNumbers."
  }
}
