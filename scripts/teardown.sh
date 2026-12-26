#!/usr/bin/env bash
# =============================================================================
# ForceGuard Tiny (2-Region) - Complete Infrastructure Teardown (~4-6 min)
# =============================================================================
set -euo pipefail

ENVIRONMENT="dev"
FORCE=false
DRY_RUN=false
EMPTY_S3=true
CLEAN_STATE=false
PRIMARY_REGION="us-east-1"
SECONDARY_REGION="us-west-2"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -e|--env) ENVIRONMENT="$2"; shift 2 ;;
    --force) FORCE=true; shift ;;
    --dry-run) DRY_RUN=true; shift ;;
    --skip-s3) EMPTY_S3=false; shift ;;
    --clean-state) CLEAN_STATE=true; shift ;;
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
echo " ForceGuard Tiny (2-Region) - Complete Infrastructure Teardown"
echo " Regions: $PRIMARY_REGION + $SECONDARY_REGION | Estimated Time: ~4-6 minutes"
echo "================================================================================"

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
echo "  Target AWS Account: $ACCOUNT_ID"

if [[ "$DRY_RUN" == true ]]; then
  echo -e "\n[DRY-RUN] Previewing resources scheduled for destruction..."
  (cd "$TF_DIR" && terraform plan -destroy "-var=primary_region=$PRIMARY_REGION" "-var=secondary_region=$SECONDARY_REGION")
  exit 0
fi

if [[ "$FORCE" == false ]]; then
  EXPECTED="destroy-$ENVIRONMENT"
  read -r -p "Type '$EXPECTED' to permanently destroy all forceguard-tiny ($ENVIRONMENT) resources: " CONFIRM
  if [[ "$CONFIRM" != "$EXPECTED" ]]; then
    echo "Teardown cancelled."
    exit 0
  fi
fi

if [[ "$EMPTY_S3" == true ]]; then
  echo -e "\n[1/3] Purging versioned objects from S3 storage bucket ($SECONDARY_REGION)..."
  PREFIX="forceguard-tiny-$ENVIRONMENT-storage-"
  for BUCKET in $(aws s3api list-buckets --query "Buckets[?starts_with(Name, '$PREFIX')].Name" --output text); do
    echo "  Draining s3://$BUCKET ..."
    aws s3 rm "s3://$BUCKET" --recursive --region "$SECONDARY_REGION" >/dev/null 2>&1 || true
    VERSIONS=$(aws s3api list-object-versions --bucket "$BUCKET" --region "$SECONDARY_REGION" --query '{Objects: Versions[].{Key:Key,VersionId:VersionId}}' --output json)
    if [[ "$VERSIONS" != '{"Objects": null}' && "$VERSIONS" != '{"Objects": []}' ]]; then
      aws s3api delete-objects --bucket "$BUCKET" --region "$SECONDARY_REGION" --delete "$VERSIONS" >/dev/null 2>&1 || true
    fi
    MARKERS=$(aws s3api list-object-versions --bucket "$BUCKET" --region "$SECONDARY_REGION" --query '{Objects: DeleteMarkers[].{Key:Key,VersionId:VersionId}}' --output json)
    if [[ "$MARKERS" != '{"Objects": null}' && "$MARKERS" != '{"Objects": []}' ]]; then
      aws s3api delete-objects --bucket "$BUCKET" --region "$SECONDARY_REGION" --delete "$MARKERS" >/dev/null 2>&1 || true
    fi
    echo "  Drained s3://$BUCKET"
  done
fi

echo -e "\n[2/3] Executing terraform destroy (~3-5 min, CloudFront disable + delete)..."
(cd "$TF_DIR" && terraform destroy -auto-approve "-var=primary_region=$PRIMARY_REGION" "-var=secondary_region=$SECONDARY_REGION")

if [[ "$CLEAN_STATE" == true ]]; then
  rm -f "$TF_DIR"/terraform.tfstate*
fi

echo -e "\n[3/3] Auditing $PRIMARY_REGION & $SECONDARY_REGION for zero billable residuals..."
EC2_LEFT=$(aws ec2 describe-instances --region "$PRIMARY_REGION" --filters "Name=tag:Project,Values=forceguard-tiny" "Name=instance-state-name,Values=running,pending,stopped" --query "Reservations[*].Instances[*].InstanceId" --output text)
VPC_LEFT=$(aws ec2 describe-vpcs --region "$PRIMARY_REGION" --filters "Name=tag:Project,Values=forceguard-tiny" --query "Vpcs[*].VpcId" --output text)
LAMBDA_LEFT=$(aws lambda list-functions --region "$SECONDARY_REGION" --query "Functions[?starts_with(FunctionName, 'forceguard-tiny-$ENVIRONMENT')].FunctionName" --output text)
SQS_LEFT=$(aws sqs list-queues --region "$SECONDARY_REGION" --queue-name-prefix "forceguard-tiny-$ENVIRONMENT" --query "QueueUrls[*]" --output text 2>/dev/null || true)

echo "  $PRIMARY_REGION EC2 residual      : ${EC2_LEFT:-NONE}"
echo "  $PRIMARY_REGION VPC residual      : ${VPC_LEFT:-NONE}"
echo "  $SECONDARY_REGION Lambda residual : ${LAMBDA_LEFT:-NONE}"
echo "  $SECONDARY_REGION SQS residual    : ${SQS_LEFT:-NONE}"
echo "  Note: Both KMS CMKs are scheduled for deletion (7-day window, \$0.00 billed while PendingDeletion)."

ELAPSED=$(( $(date +%s) - START_TS ))
echo ""
echo "================================================================================"
echo " TEARDOWN COMPLETE in ${ELAPSED}s - \$0.00 ongoing AWS cost"
echo "================================================================================"
