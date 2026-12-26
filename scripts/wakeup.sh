#!/usr/bin/env bash
# =============================================================================
# ForceGuard Tiny - WAKEUP Mode (~60-90 sec) -> Starts EC2 & Waits for SSM
# =============================================================================
set -euo pipefail

ENVIRONMENT="dev"
PRIMARY_REGION="us-east-1"
SKIP_SSM_WAIT=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    -e|--env) ENVIRONMENT="$2"; shift 2 ;;
    -r|--primary-region) PRIMARY_REGION="$2"; shift 2 ;;
    --skip-ssm-wait) SKIP_SSM_WAIT=true; shift ;;
    -p|--profile) export AWS_PROFILE="$2"; shift 2 ;;
    *) echo "Unknown argument: $1"; exit 1 ;;
  esac
done

START_TS=$(date +%s)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TF_DIR="$PROJECT_ROOT/terraform/environments/$ENVIRONMENT"

echo "================================================================================"
echo " ForceGuard Tiny - WAKEUP Mode (Resume EC2 Host & Verify SSM)"
echo " Estimated Time: ~60-90 seconds | Active Cost: ~\$0.015/hr (~\$14.22/mo 24/7)"
echo "================================================================================"

INSTANCE_ID=""
if [[ -f "$TF_DIR/terraform.tfstate" ]]; then
  INSTANCE_ID=$(cd "$TF_DIR" && terraform output -raw ec2_instance_id 2>/dev/null || true)
fi

if [[ -z "$INSTANCE_ID" ]]; then
  INSTANCE_ID=$(aws ec2 describe-instances --region "$PRIMARY_REGION" \
    --filters "Name=tag:Project,Values=forceguard-tiny" "Name=tag:Environment,Values=$ENVIRONMENT" "Name=instance-state-name,Values=stopped,stopping,pending,running" \
    --query "Reservations[0].Instances[0].InstanceId" --output text)
fi

if [[ -z "$INSTANCE_ID" || "$INSTANCE_ID" == "None" ]]; then
  echo "ERROR: No forceguard-tiny EC2 instance found in $PRIMARY_REGION ($ENVIRONMENT)."
  exit 1
fi

STATE=$(aws ec2 describe-instances --instance-ids "$INSTANCE_ID" --region "$PRIMARY_REGION" --query "Reservations[0].Instances[0].State.Name" --output text)
if [[ "$STATE" == "running" ]]; then
  echo "  EC2 host $INSTANCE_ID is already running."
else
  echo "  Starting EC2 host $INSTANCE_ID in $PRIMARY_REGION (current state: $STATE)..."
  aws ec2 start-instances --instance-ids "$INSTANCE_ID" --region "$PRIMARY_REGION" >/dev/null
  echo "  Waiting for instance to reach 'running' state..."
  aws ec2 wait instance-running --instance-ids "$INSTANCE_ID" --region "$PRIMARY_REGION"
fi

PRIVATE_IP=$(aws ec2 describe-instances --instance-ids "$INSTANCE_ID" --region "$PRIMARY_REGION" --query "Reservations[0].Instances[0].PrivateIpAddress" --output text)
PUBLIC_IP=$(aws ec2 describe-instances --instance-ids "$INSTANCE_ID" --region "$PRIMARY_REGION" --query "Reservations[0].Instances[0].PublicIpAddress" --output text)

SSM_STATUS="Unknown"
if [[ "$SKIP_SSM_WAIT" == false ]]; then
  echo "  Waiting for AWS SSM Agent to report Online (up to 90s)..."
  for _ in $(seq 1 18); do
    SSM_STATUS=$(aws ssm describe-instance-information --region "$PRIMARY_REGION" --filters "Key=InstanceIds,Values=$INSTANCE_ID" --query "InstanceInformationList[0].PingStatus" --output text 2>/dev/null || true)
    if [[ "$SSM_STATUS" == "Online" ]]; then
      echo "  SSM Agent is Online!"
      break
    fi
    sleep 5
  done
fi

ELAPSED=$(( $(date +%s) - START_TS ))
echo ""
echo "================================================================================"
echo " WAKEUP COMPLETE in ${ELAPSED}s"
echo "================================================================================"
echo " EC2 Instance ID : $INSTANCE_ID ($PRIMARY_REGION)"
echo " Private IP      : $PRIVATE_IP"
echo " Public IP       : $PUBLIC_IP"
echo " SSM Status      : $SSM_STATUS"
echo " Ready for ForceGuard scan & PQC upgrade! Run './sleep.sh' when done."
echo "================================================================================"
