# =============================================================================
# ForceGuard Tiny (2-Region) - Makefile
# Unified Operations: deploy, verify, sleep, wakeup, teardown
# =============================================================================

.DEFAULT_GOAL := help
.PHONY: help deploy verify sleep wakeup teardown dry-run-teardown status

ENV              ?= dev
PRIMARY_REGION   ?= us-east-1
SECONDARY_REGION ?= us-west-2
AUTO_APPROVE     ?= false
FORCE            ?= false
PROFILE          ?=

ifeq ($(OS),Windows_NT)
    PWSH_BIN ?= powershell
    SHELL_CMD := $(PWSH_BIN) -NoProfile -ExecutionPolicy Bypass -File
    DEPLOY_CMD = $(SHELL_CMD) scripts/deploy.ps1 -Environment $(ENV) -PrimaryRegion $(PRIMARY_REGION) -SecondaryRegion $(SECONDARY_REGION) $(if $(filter true,$(AUTO_APPROVE)),-AutoApprove,) $(if $(PROFILE),-AwsProfile $(PROFILE),)
    VERIFY_CMD = $(SHELL_CMD) scripts/verify.ps1 -Environment $(ENV) -PrimaryRegion $(PRIMARY_REGION) -SecondaryRegion $(SECONDARY_REGION) $(if $(PROFILE),-AwsProfile $(PROFILE),)
    SLEEP_CMD = $(SHELL_CMD) scripts/sleep.ps1 -Environment $(ENV) -PrimaryRegion $(PRIMARY_REGION) $(if $(PROFILE),-AwsProfile $(PROFILE),)
    WAKEUP_CMD = $(SHELL_CMD) scripts/wakeup.ps1 -Environment $(ENV) -PrimaryRegion $(PRIMARY_REGION) $(if $(PROFILE),-AwsProfile $(PROFILE),)
    TEARDOWN_CMD = $(SHELL_CMD) scripts/teardown.ps1 -Environment $(ENV) -PrimaryRegion $(PRIMARY_REGION) -SecondaryRegion $(SECONDARY_REGION) $(if $(filter true,$(FORCE)),-Force,) $(if $(PROFILE),-AwsProfile $(PROFILE),)
    DRY_RUN_CMD = $(SHELL_CMD) scripts/teardown.ps1 -Environment $(ENV) -PrimaryRegion $(PRIMARY_REGION) -SecondaryRegion $(SECONDARY_REGION) -DryRun $(if $(PROFILE),-AwsProfile $(PROFILE),)
else
    DEPLOY_CMD = bash ./scripts/deploy.sh -e $(ENV) -r $(PRIMARY_REGION) --secondary-region $(SECONDARY_REGION) $(if $(filter true,$(AUTO_APPROVE)),-y,) $(if $(PROFILE),-p $(PROFILE),)
    VERIFY_CMD = bash ./scripts/verify.sh -e $(ENV) -r $(PRIMARY_REGION) --secondary-region $(SECONDARY_REGION) $(if $(PROFILE),-p $(PROFILE),)
    SLEEP_CMD = bash ./scripts/sleep.sh -e $(ENV) -r $(PRIMARY_REGION) $(if $(PROFILE),-p $(PROFILE),)
    WAKEUP_CMD = bash ./scripts/wakeup.sh -e $(ENV) -r $(PRIMARY_REGION) $(if $(PROFILE),-p $(PROFILE),)
    TEARDOWN_CMD = bash ./scripts/teardown.sh -e $(ENV) -r $(PRIMARY_REGION) --secondary-region $(SECONDARY_REGION) $(if $(filter true,$(FORCE)),--force,) $(if $(PROFILE),-p $(PROFILE),)
    DRY_RUN_CMD = bash ./scripts/teardown.sh -e $(ENV) -r $(PRIMARY_REGION) --secondary-region $(SECONDARY_REGION) --dry-run $(if $(PROFILE),-p $(PROFILE),)
endif

help:
	@echo "================================================================================"
	@echo " ForceGuard Tiny (2-Region: us-east-1 + us-west-2) - Operations"
	@echo "================================================================================"
	@echo "   deploy            (~4-6 min)   Provision 2-region stack + web UI + verify"
	@echo "   verify            (~15-25 sec) Audit 2-region resources + EventBridge->S3 test"
	@echo "   sleep             (~30-60 sec) Stop EC2 host (drops cost to ~$$2.98/mo)"
	@echo "   wakeup            (~60-90 sec) Start EC2 host & wait for SSM Online"
	@echo "   teardown          (~4-6 min)   Empty S3 + destroy all resources ($$0.00 cost)"
	@echo "   dry-run-teardown  (~15-20 sec) Preview resources scheduled for destruction"
	@echo "   status            (~2 sec)     Show Terraform outputs"
	@echo "================================================================================"

deploy:
	@$(DEPLOY_CMD)

verify:
	@$(VERIFY_CMD)

sleep:
	@$(SLEEP_CMD)

wakeup:
	@$(WAKEUP_CMD)

teardown:
	@$(TEARDOWN_CMD)

dry-run-teardown:
	@$(DRY_RUN_CMD)

status:
	@cd terraform/environments/$(ENV) && terraform output
