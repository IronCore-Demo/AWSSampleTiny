output "event_bus_name" {
  value       = aws_cloudwatch_event_bus.main.name
  description = "EventBridge custom bus name"
}

output "event_bus_arn" {
  value       = aws_cloudwatch_event_bus.main.arn
  description = "EventBridge custom bus ARN"
}

output "sqs_queue_url" {
  value       = aws_sqs_queue.events.url
  description = "SQS events queue URL"
}

output "sqs_queue_arn" {
  value       = aws_sqs_queue.events.arn
  description = "SQS events queue ARN"
}

output "sqs_dlq_arn" {
  value       = aws_sqs_queue.dlq.arn
  description = "SQS dead-letter queue ARN"
}
