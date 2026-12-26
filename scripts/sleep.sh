#!/usr/bin/env bash
# =============================================================================
# ForceGuard Tiny - SLEEP Mode (~30-60 sec) -> Drops cost to ~$2.98/mo
# =============================================================================
set -euo pipefail

ENVIRONMENT="dev"
PRIMARY_REGION="us-east-1"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -e|--env) ENVIRONMENT="$2"; shift 2 ;;
    -r|--primary-region) PRIMARY_REGION="$2"; shift 2 ;;
    -p|--profile) export AWS_PROFILE="$2"; shift 2 ;;
    *) echo "Unknown argument: $1"; exit 1 ;;
  esac
done

START_TS=$(date +%s)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TF_DIR="$PROJECT_ROOT/terraform/environments/$ENVIRONMENT"

echo "================================================================================"
echo " ForceGuard Tiny - SLEEP Mode (Pause EC2 & Public IPv4 Billing)"
echo " Estimated Time: ~30-60 seconds | Standing Cost While Sleeping: ~\$2.98/mo"
echo "================================================================================"

INSTANCE_ID=""
if [[ -f "$TF_DIR/terraform.tfstate" ]]; then
  INSTANCE_ID=$(cd "$TF_DIR" && terraform output -raw ec2_instance_id 2>/dev/null || true)
fi

if [[ -z "$INSTANCE_ID" ]]; then
  INSTANCE_ID=$(aws ec2 describe-instances --region "$PRIMARY_REGION" \
    --filters "Name=tag:Project,Values=forceguard-tiny" "Name=tag:Environment,Values=$ENVIRONMENT" "Name=instance-state-name,Values=running,pending,stopping,stopped" \
    --query "Reservations[0].Instances[0].InstanceId" --output text)
fi

if [[ -z "$INSTANCE_ID" || "$INSTANCE_ID" == "None" ]]; then
  echo "ERROR: No forceguard-tiny EC2 instance found in $PRIMARY_REGION ($ENVIRONMENT)."
  exit 1
fi

STATE=$(aws ec2 describe-instances --instance-ids "$INSTANCE_ID" --region "$PRIMARY_REGION" --query "Reservations[0].Instances[0].State.Name" --output text)
if [[ "$STATE" == "stopped" ]]; then
  echo "  EC2 host $INSTANCE_ID is already stopped (sleeping)."
else
  echo "  Stopping EC2 host $INSTANCE_ID in $PRIMARY_REGION (current state: $STATE)..."
  aws ec2 stop-instances --instance-ids "$INSTANCE_ID" --region "$PRIMARY_REGION" >/dev/null
  echo "  Waiting for instance to reach 'stopped' state..."
  aws ec2 wait instance-stopped --instance-ids "$INSTANCE_ID" --region "$PRIMARY_REGION"
fi

ELAPSED=$(( $(date +%s) - START_TS ))
echo ""
echo "================================================================================"
echo " SLEEP MODE ACTIVE in ${ELAPSED}s"
echo "================================================================================"
echo " EC2 Host ($INSTANCE_ID): STOPPED (\$0.00/hr compute, \$0.00/hr public IPv4)"
echo " Serverless Tier (S3, Lambda, CloudFront, EventBridge, SQS): STILL ONLINE (\$0/mo)"
echo " Standing Cost: ~\$2.98/month (12 GB EBS + 2 KMS keys)"
echo " Run './wakeup.sh' (~60-90s) when ready to demo ForceGuard again."
echo "================================================================================"
