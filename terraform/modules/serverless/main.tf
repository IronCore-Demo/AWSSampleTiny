locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# =============================================================================
# Serverless Compute + API Gateway (Secondary Region: us-west-2, $0.00/mo idle)
# Co-located with S3 Storage & EventBridge/SQS Message Bus for native triggers.
# =============================================================================
resource "aws_cloudwatch_log_group" "lambda_logs" {
  name              = "/aws/lambda/${local.name_prefix}-api"
  retention_in_days = 7

  tags = {
    Name        = "${local.name_prefix}-lambda-logs"
    Environment = var.environment
  }
}

resource "aws_lambda_function" "api" {
  function_name    = "${local.name_prefix}-api"
  description      = "ForceGuard Tiny demo API handler and EventBridge/SQS event processor"
  role             = var.lambda_role_arn
  runtime          = var.lambda_runtime
  handler          = "index.handler"
  filename         = var.lambda_zip_path
  source_code_hash = filebase64sha256(var.lambda_zip_path)
  memory_size      = 128
  timeout          = 15

  environment {
    variables = {
      PROJECT_NAME       = var.project_name
      ENVIRONMENT        = var.environment
      PRIMARY_REGION     = var.primary_region
      SECONDARY_REGION   = var.secondary_region
      STORAGE_BUCKET     = var.storage_bucket_name
      EVENT_BUS_NAME     = var.event_bus_name
      SQS_QUEUE_URL      = var.sqs_queue_url
      SYMMETRIC_KMS_ARN  = var.kms_symmetric_key_arn
      RSA_KMS_ARN        = var.kms_rsa_key_arn
      EC2_INSTANCE_ID    = var.ec2_instance_id
    }
  }

  depends_on = [aws_cloudwatch_log_group.lambda_logs]

  tags = {
    Name        = "${local.name_prefix}-api"
    Environment = var.environment
    Tier        = "ServerlessCompute"
  }
}

# Native Same-Region Trigger: SQS Queue (fed by EventBridge) -> Lambda
resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  event_source_arn = var.sqs_queue_arn
  function_name    = aws_lambda_function.api.arn
  batch_size       = 5
  enabled          = true
}

# API Gateway v2 (HTTP API) — $0.00/mo idle
resource "aws_apigatewayv2_api" "http_api" {
  name          = "${local.name_prefix}-http-api"
  protocol_type = "HTTP"
  description   = "ForceGuard Tiny HTTP API fronting Lambda"

  cors_configuration {
    allow_origins = ["*"]
    allow_methods = ["GET", "POST", "OPTIONS"]
    allow_headers = ["content-type"]
    max_age       = 300
  }

  tags = {
    Name        = "${local.name_prefix}-http-api"
    Environment = var.environment
    Tier        = "Service"
  }
}

resource "aws_apigatewayv2_integration" "lambda" {
  api_id                 = aws_apigatewayv2_api.http_api.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.api.invoke_arn
  integration_method     = "POST"
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "health" {
  api_id    = aws_apigatewayv2_api.http_api.id
  route_key = "GET /api/health"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}

resource "aws_apigatewayv2_route" "status" {
  api_id    = aws_apigatewayv2_api.http_api.id
  route_key = "GET /api/status"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}

resource "aws_apigatewayv2_route" "events" {
  api_id    = aws_apigatewayv2_api.http_api.id
  route_key = "POST /api/events"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.http_api.id
  name        = "$default"
  auto_deploy = true

  tags = {
    Name        = "${local.name_prefix}-api-stage"
    Environment = var.environment
  }
}

resource "aws_lambda_permission" "allow_apigw" {
  statement_id  = "AllowExecutionFromAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.http_api.execution_arn}/*/*"
}
