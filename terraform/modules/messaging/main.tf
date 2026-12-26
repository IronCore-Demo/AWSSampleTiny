locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# =============================================================================
# Message Bus: Amazon EventBridge Custom Bus -> SQS Queue + DLQ ($0.00/mo idle)
# Co-located in Secondary Region (us-west-2) with S3 & Lambda
# =============================================================================
resource "aws_cloudwatch_event_bus" "main" {
  name = "${local.name_prefix}-event-bus"

  tags = {
    Name        = "${local.name_prefix}-event-bus"
    Environment = var.environment
    Tier        = "MessageBus"
  }
}

resource "aws_sqs_queue" "dlq" {
  name                      = "${local.name_prefix}-events-dlq"
  message_retention_seconds = 1209600 # 14 days
  kms_master_key_id         = var.kms_symmetric_key_arn

  tags = {
    Name        = "${local.name_prefix}-events-dlq"
    Environment = var.environment
    Tier        = "MessageBus"
  }
}

resource "aws_sqs_queue" "events" {
  name                       = "${local.name_prefix}-events-queue"
  visibility_timeout_seconds = 60
  message_retention_seconds  = 86400
  receive_wait_time_seconds  = 20
  kms_master_key_id          = var.kms_symmetric_key_arn

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 3
  })

  tags = {
    Name        = "${local.name_prefix}-events-queue"
    Environment = var.environment
    Tier        = "MessageBus"
  }
}

resource "aws_cloudwatch_event_rule" "app_events" {
  name           = "${local.name_prefix}-events-rule"
  description    = "Routes forceguard-tiny domain events from EventBridge Custom Bus to SQS"
  event_bus_name = aws_cloudwatch_event_bus.main.name

  event_pattern = jsonencode({
    source = ["forceguard.tiny.app"]
  })

  tags = {
    Name        = "${local.name_prefix}-events-rule"
    Environment = var.environment
  }
}

resource "aws_cloudwatch_event_target" "to_sqs" {
  rule           = aws_cloudwatch_event_rule.app_events.name
  event_bus_name = aws_cloudwatch_event_bus.main.name
  target_id      = "SendToEventsQueue"
  arn            = aws_sqs_queue.events.arn
}

resource "aws_sqs_queue_policy" "allow_eventbridge" {
  queue_url = aws_sqs_queue.events.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowEventBridgeSendMessage"
        Effect    = "Allow"
        Principal = { Service = "events.amazonaws.com" }
        Action    = "sqs:SendMessage"
        Resource  = aws_sqs_queue.events.arn
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = aws_cloudwatch_event_rule.app_events.arn
          }
        }
      }
    ]
  })
}
