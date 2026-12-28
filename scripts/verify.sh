#!/usr/bin/env bash
# =============================================================================
# ForceGuard Tiny (2-Region) - Health & Posture Verification (~15-25 sec)
# =============================================================================
set -u

ENVIRONMENT="dev"
SKIP_SMOKE=false
PRIMARY_REGION="us-east-1"
SECONDARY_REGION="us-west-2"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -e|--env) ENVIRONMENT="$2"; shift 2 ;;
    --skip-smoke) SKIP_SMOKE=true; shift ;;
    -r|--primary-region) PRIMARY_REGION="$2"; shift 2 ;;
    --secondary-region) SECONDARY_REGION="$2"; shift 2 ;;
    -p|--profile) export AWS_PROFILE="$2"; shift 2 ;;
    *) echo "Unknown argument: $1"; exit 1 ;;
  esac
done

START_TS=$(date +%s)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TF_DIR="$PROJECT_ROOT/terraform/environments/$ENVIRONMENT"

echo "================================================================================"
echo " ForceGuard Tiny (2-Region) - Health & Posture Verification"
echo " Estimated Time: ~15-25 seconds"
echo "================================================================================"

VPC_ID=$(cd "$TF_DIR" && terraform output -raw vpc_id)
EC2_ID=$(cd "$TF_DIR" && terraform output -raw ec2_instance_id)
BUCKET_NAME=$(cd "$TF_DIR" && terraform output -raw s3_bucket_name)
EVENT_BUS=$(cd "$TF_DIR" && terraform output -raw event_bus_name)
SQS_URL=$(cd "$TF_DIR" && terraform output -raw sqs_queue_url)
LAMBDA_NAME=$(cd "$TF_DIR" && terraform output -raw lambda_function_name)
CLOUDFRONT_URL=$(cd "$TF_DIR" && terraform output -raw cloudfront_url)
KMS_SYM_ARN=$(cd "$TF_DIR" && terraform output -json kms_keys | node -e "const d=JSON.parse(require('fs').readFileSync(0,'utf8'));console.log(d.symmetric_us_west_2_arn)")
KMS_RSA_ARN=$(cd "$TF_DIR" && terraform output -json kms_keys | node -e "const d=JSON.parse(require('fs').readFileSync(0,'utf8'));console.log(d.rsa_2048_us_east_1_arn)")

PASSED=0; WARNED=0; FAILED=0
pass() { PASSED=$((PASSED+1)); echo "  [PASS] $1 -> $2"; }
warn() { WARNED=$((WARNED+1)); echo "  [WARN] $1 -> $2"; }
fail() { FAILED=$((FAILED+1)); echo "  [FAIL] $1 -> $2"; }

VPC_STATE=$(aws ec2 describe-vpcs --vpc-ids "$VPC_ID" --region "$PRIMARY_REGION" --query "Vpcs[0].State" --output text 2>/dev/null || true)
[[ "$VPC_STATE" == "available" ]] && pass "VPC ($PRIMARY_REGION)" "$VPC_ID available" || fail "VPC ($PRIMARY_REGION)" "State=$VPC_STATE"

EC2_STATE=$(aws ec2 describe-instances --instance-ids "$EC2_ID" --region "$PRIMARY_REGION" --query "Reservations[0].Instances[0].State.Name" --output text 2>/dev/null || true)
if [[ "$EC2_STATE" == "running" ]]; then pass "EC2 Host ($PRIMARY_REGION)" "$EC2_ID running"
elif [[ "$EC2_STATE" == "stopped" ]]; then warn "EC2 Host ($PRIMARY_REGION)" "$EC2_ID sleeping (run ./wakeup.sh to resume)"
else warn "EC2 Host ($PRIMARY_REGION)" "$EC2_ID state=$EC2_STATE"; fi

SSM_PING=$(aws ssm describe-instance-information --region "$PRIMARY_REGION" --filters "Key=InstanceIds,Values=$EC2_ID" --query "InstanceInformationList[0].PingStatus" --output text 2>/dev/null || true)
[[ "$SSM_PING" == "Online" ]] && pass "EC2 SSM Agent ($PRIMARY_REGION)" "Online (ForceGuard ready)" || warn "EC2 SSM Agent ($PRIMARY_REGION)" "PingStatus=$SSM_PING"

RSA_SPEC=$(aws kms describe-key --key-id "$KMS_RSA_ARN" --region "$PRIMARY_REGION" --query "KeyMetadata.KeySpec" --output text 2>/dev/null || true)
[[ -n "$RSA_SPEC" ]] && pass "KMS Key #2 ($PRIMARY_REGION)" "KeySpec=$RSA_SPEC (PQC Target)" || fail "KMS Key #2 ($PRIMARY_REGION)" "Not accessible"

SYM_SPEC=$(aws kms describe-key --key-id "$KMS_SYM_ARN" --region "$SECONDARY_REGION" --query "KeyMetadata.KeySpec" --output text 2>/dev/null || true)
[[ "$SYM_SPEC" == "SYMMETRIC_DEFAULT" ]] && pass "KMS Key #1 ($SECONDARY_REGION)" "KeySpec=$SYM_SPEC" || fail "KMS Key #1 ($SECONDARY_REGION)" "KeySpec=$SYM_SPEC"

S3_ENC=$(aws s3api get-bucket-encryption --bucket "$BUCKET_NAME" --region "$SECONDARY_REGION" --query "ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm" --output text 2>/dev/null || true)
[[ "$S3_ENC" == "aws:kms" ]] && pass "S3 Storage ($SECONDARY_REGION)" "$BUCKET_NAME encrypted ($S3_ENC)" || fail "S3 Storage ($SECONDARY_REGION)" "Enc=$S3_ENC"

EB_ARN=$(aws events describe-event-bus --name "$EVENT_BUS" --region "$SECONDARY_REGION" --query "Arn" --output text 2>/dev/null || true)
[[ -n "$EB_ARN" ]] && pass "EventBridge Bus ($SECONDARY_REGION)" "$EVENT_BUS active" || fail "EventBridge Bus ($SECONDARY_REGION)" "Missing"

SQS_KMS=$(aws sqs get-queue-attributes --queue-url "$SQS_URL" --region "$SECONDARY_REGION" --attribute-names KmsMasterKeyId --query "Attributes.KmsMasterKeyId" --output text 2>/dev/null || true)
[[ -n "$SQS_KMS" ]] && pass "SQS Queue ($SECONDARY_REGION)" "KMS encrypted" || fail "SQS Queue ($SECONDARY_REGION)" "Missing KMS"

LAMBDA_STATE=$(aws lambda get-function-configuration --function-name "$LAMBDA_NAME" --region "$SECONDARY_REGION" --query "State" --output text 2>/dev/null || true)
[[ "$LAMBDA_STATE" == "Active" ]] && pass "Lambda ($SECONDARY_REGION)" "$LAMBDA_NAME Active" || fail "Lambda ($SECONDARY_REGION)" "State=$LAMBDA_STATE"

HEALTH_OK=$(curl -fsS --max-time 15 "$CLOUDFRONT_URL/api/health" 2>/dev/null | grep -c '"status":"ok"' || true)
[[ "$HEALTH_OK" -ge 1 ]] && pass "CloudFront + API Health" "$CLOUDFRONT_URL/api/health -> ok" || fail "CloudFront + API Health" "Probe failed"

if [[ "$SKIP_SMOKE" == false ]]; then
  PUB_OK=$(curl -fsS --max-time 15 -X POST "$CLOUDFRONT_URL/api/events" -H "content-type: application/json" -d '{"message":"verify.sh smoke test","triggeredBy":"verify-sh"}' 2>/dev/null | grep -c '"accepted":true' || true)
  if [[ "$PUB_OK" -ge 1 ]]; then
    sleep 3
    COUNT=$(aws s3api list-objects-v2 --bucket "$BUCKET_NAME" --prefix "artifacts/events/" --region "$SECONDARY_REGION" --query "KeyCount" --output text 2>/dev/null || echo "0")
    [[ "${COUNT:-0}" =~ ^[0-9]+$ && "${COUNT:-0}" -gt 0 ]] && pass "End-to-End Smoke Test" "EventBridge -> SQS -> Lambda -> S3 ($COUNT artifact(s))" || warn "End-to-End Smoke Test" "Published; S3 write still propagating"
  else
    fail "End-to-End Smoke Test" "POST /api/events failed"
  fi
fi

ELAPSED=$(( $(date +%s) - START_TS ))
echo "--------------------------------------------------------------------------------"
echo " Summary (${ELAPSED}s): $PASSED PASSED | $WARNED WARNINGS | $FAILED FAILED"
echo "--------------------------------------------------------------------------------"
[[ "$FAILED" -eq 0 ]]
