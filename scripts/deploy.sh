#!/usr/bin/env bash
# =============================================================================
# ForceGuard Tiny (2-Region) - Automated Deployment (~4-6 minutes)
# =============================================================================
set -euo pipefail

ENVIRONMENT="dev"
AUTO_APPROVE=false
BUILD_FRONTEND=true
RUN_VERIFY=true
SKIP_SMOKE=false
PRIMARY_REGION="us-east-1"
SECONDARY_REGION="us-west-2"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -e|--env) ENVIRONMENT="$2"; shift 2 ;;
    -y|--auto-approve) AUTO_APPROVE=true; shift ;;
    --skip-frontend) BUILD_FRONTEND=false; shift ;;
    --skip-verify) RUN_VERIFY=false; shift ;;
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
LAMBDA_DIR="$PROJECT_ROOT/lambda"
WEB_DIR="$PROJECT_ROOT/web"

echo "================================================================================"
echo " ForceGuard Tiny (2-Region) - Automated Deployment"
echo " Regions: $PRIMARY_REGION (Host/KMS-RSA/CDN) + $SECONDARY_REGION (S3/EventBridge/Lambda/KMS-AES)"
echo " Estimated Time: ~4-6 minutes | Cost: ~\$14.22/mo (24/7) or ~\$2.98/mo (sleep)"
echo "================================================================================"

echo -e "\n[1/5] Validating prerequisites & AWS credentials..."
for cmd in aws terraform node npm; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "Missing required tool: $cmd"; exit 1; }
done
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
echo "  Authenticated AWS Account: $ACCOUNT_ID"

echo -e "\n[2/5] Packaging Lambda function (lambda/lambda.zip)..."
(cd "$LAMBDA_DIR" && rm -f lambda.zip && zip -q lambda.zip index.mjs)
echo "  Packaged: $LAMBDA_DIR/lambda.zip"

echo -e "\n[3/5] Provisioning 2-region AWS infrastructure via Terraform (~2.5-4 min)..."
pushd "$TF_DIR" >/dev/null
terraform init -upgrade
APPLY_ARGS=(apply "-var=primary_region=$PRIMARY_REGION" "-var=secondary_region=$SECONDARY_REGION")
if [[ "$AUTO_APPROVE" == true ]]; then APPLY_ARGS+=(-auto-approve); fi
terraform "${APPLY_ARGS[@]}"

BUCKET_NAME=$(terraform output -raw s3_bucket_name)
DIST_ID=$(terraform output -raw cloudfront_distribution_id)
CLOUDFRONT_URL=$(terraform output -raw cloudfront_url)
EC2_ID=$(terraform output -raw ec2_instance_id)
VPC_ID=$(terraform output -raw vpc_id)
EVENT_BUS=$(terraform output -raw event_bus_name)
popd >/dev/null

if [[ "$BUILD_FRONTEND" == true ]]; then
  echo -e "\n[4/5] Building and uploading React dashboard to s3://$BUCKET_NAME/web/ (~30-45 sec)..."
  pushd "$WEB_DIR" >/dev/null
  [[ -d node_modules ]] || npm install
  npm run build
  popd >/dev/null
  aws s3 sync "$WEB_DIR/dist" "s3://$BUCKET_NAME/web/" --region "$SECONDARY_REGION" --delete
  aws cloudfront create-invalidation --distribution-id "$DIST_ID" --paths "/*" >/dev/null
  echo "  Dashboard deployed & CloudFront invalidation triggered."
else
  echo -e "\n[4/5] Skipping frontend build."
fi

if [[ "$RUN_VERIFY" == true ]]; then
  echo -e "\n[5/5] Running post-deployment verification (~15-25 sec)..."
  VERIFY_ARGS=(-e "$ENVIRONMENT" -r "$PRIMARY_REGION" --secondary-region "$SECONDARY_REGION")
  if [[ "$SKIP_SMOKE" == true ]]; then VERIFY_ARGS+=(--skip-smoke); fi
  bash "$SCRIPT_DIR/verify.sh" "${VERIFY_ARGS[@]}"
else
  echo -e "\n[5/5] Skipping verification."
fi

ELAPSED=$(( $(date +%s) - START_TS ))
echo ""
echo "================================================================================"
echo " DEPLOYMENT COMPLETE in ${ELAPSED}s"
echo "================================================================================"
echo " Dashboard & API URL : $CLOUDFRONT_URL"
echo " ForceGuard VPC ID   : $VPC_ID ($PRIMARY_REGION)"
echo " ForceGuard EC2 ID   : $EC2_ID ($PRIMARY_REGION, SSM-managed t3.micro)"
echo " Storage S3 Bucket   : $BUCKET_NAME ($SECONDARY_REGION)"
echo " Message Bus         : $EVENT_BUS ($SECONDARY_REGION)"
echo ""
echo " Next Commands:"
echo "   Pause billing (~\$2.98/mo) : ./sleep.sh"
echo "   Resume host (~60-90s)     : ./wakeup.sh"
echo "   Full \$0.00 teardown       : ./teardown.sh"
echo "================================================================================"
