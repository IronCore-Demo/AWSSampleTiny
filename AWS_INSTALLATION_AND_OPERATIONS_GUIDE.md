# ForceGuard Tiny — AWS Installation, Cost & Operations Guide
## 2-Region Low-Cost Demo (`us-east-1` + `us-west-2`) with Deploy, Verify, Sleep, Wakeup & Zero-Cost Teardown

This guide covers end-to-end AWS provisioning, live **ForceGuard** discovery and Post-Quantum Cryptography (PQC) upgrade targeting, low-cost **Sleep / Wakeup** lifecycle management, and verified **$0.00** teardown.

---

## Table of Contents
1. [Prerequisites & Workstation Setup](#1-prerequisites--workstation-setup)
2. [2-Region Architecture Overview](#2-2-region-architecture-overview)
3. [Estimated Cloud Running Costs (Active, Sleep & Teardown)](#3-estimated-cloud-running-costs-active-sleep--teardown)
4. [Command Reference & Estimated Execution Times](#4-command-reference--estimated-execution-times)
5. [Step 1: Deploy (`~4–6 minutes`)](#step-1-deploy-46-minutes)
6. [Step 2: ForceGuard Targeting & PQC Upgrade Targets](#step-2-forceguard-targeting--pqc-upgrade-targets)
7. [Step 3: Verify (`~15–25 seconds`)](#step-3-verify-1525-seconds)
8. [Step 4: Sleep & Wakeup Between Demos (`~30–90 seconds`)](#step-4-sleep--wakeup-between-demos-3090-seconds)
9. [Step 5: Complete Teardown & $0.00 Audit (`~4–6 minutes`)](#step-5-complete-teardown--000-audit-46-minutes)

---

## 1. Prerequisites & Workstation Setup

| Tool | Minimum Version | Purpose | Check Command |
|---|---|---|---|
| **AWS CLI** | `v2.15+` | AWS API interaction across `us-east-1` & `us-west-2` | `aws --version` |
| **Terraform** | `v1.5+` | 2-region Infrastructure as Code provisioning | `terraform -version` |
| **Node.js & npm** | `v20.x LTS+` | React dashboard build & cross-platform runner | `node -v` |
| **PowerShell or Bash** | PowerShell 5.1+ / Bash 5+ | Automated lifecycle scripts | `$PSVersionTable.PSVersion` / `bash --version` |

Verify your AWS credentials before deploying:
```powershell
aws sts get-caller-identity
```

---

## 2. 2-Region Architecture Overview

The stack splits cleanly across **2 AWS regions** with **zero NAT Gateways**, **zero VPC peering**, and **exactly 2 KMS keys (Pair A)**:

| Region | Role | Provisioned Resources |
|---|---|---|
| **`us-east-1`** *(Primary)* | Host Compute, Edge & Asymmetric PQC Crypto | • Lightweight VPC (`10.0.0.0/16`) + 1 Public Subnet (`10.0.1.0/24`) + IGW (0 NAT GWs)<br>• 1 × Ubuntu 22.04 LTS EC2 (`t3.micro`, 12 GB `gp3`, auto-assigned Public IPv4, SSM-managed, zero public SSH)<br>• Legacy host stack: OpenSSL 3.0.2, OpenSSH 22, Nginx (HTTP:80 + TLS 1.2 RSA-2048:443), Node.js API:3006<br>• **KMS Key #2:** `RSA_2048` (`ENCRYPT_DECRYPT`) — ForceGuard PQC upgrade target (`RSA_2048` → `ML_KEM_768`)<br>• **Amazon CloudFront** (global edge CDN serving `/web` from `us-west-2` S3 via OAC + `/api/*` from `us-west-2` API Gateway) |
| **`us-west-2`** *(Secondary)* | Storage, Message Bus & Serverless Compute | • **KMS Key #1:** `SYMMETRIC_DEFAULT` (AES-256) encrypting S3 + SQS + CloudFront OAC<br>• **1 × Amazon S3 Bucket** (`/web/*` React dashboard + `/artifacts/events/*` persisted payloads)<br>• **EventBridge Custom Event Bus** (`forceguard-tiny-dev-event-bus`) → Rule → **SQS Queue + DLQ**<br>• **1 × AWS Lambda** (`nodejs20.x`) handling both HTTP API routes and SQS event consumption<br>• **API Gateway (HTTP API)** exposing `/api/health`, `/api/status`, and `POST /api/events` |

---

## 3. Estimated Cloud Running Costs (Active, Sleep & Teardown)

### 3.1 Itemized Monthly Cost Breakdown (Standard On-Demand, Before Free Tier)

| AWS Component | Region | Configuration | Active 24/7 Cost | Sleep Mode Cost* |
|---|---|---|---:|---:|
| **EC2 Compute (`t3.micro`)** | `us-east-1` | 2 vCPU, 1 GB RAM (`$0.0104/hr × 730`) | **$7.59** | **$0.00** |
| **Auto-Assigned Public IPv4** | `us-east-1` | Replaces $36.50 NAT GW (`$0.005/hr × 730`, no EIP) | **$3.65** | **$0.00** |
| **EBS Root Volume (`gp3`)** | `us-east-1` | 12 GB encrypted SSD (`$0.08/GB-mo`) | **$0.96** | **$0.96** |
| **AWS KMS Key #2 (`RSA_2048`)** | `us-east-1` | Asymmetric PQC migration target (`$1.00/key/mo`) | **$1.00** | **$1.00** |
| **AWS KMS Key #1 (`AES-256`)** | `us-west-2` | Symmetric CMK for S3 & SQS (`$1.00/key/mo`) | **$1.00** | **$1.00** |
| **Amazon S3 Storage** | `us-west-2` | 1 versioned bucket (<1 GB demo assets/events) | **~$0.02** | **~$0.02** |
| **EventBridge + SQS + DLQ** | `us-west-2` | Pay-per-event + 1M SQS req/mo Always Free | **$0.00** | **$0.00** |
| **AWS Lambda + HTTP API** | `us-west-2` | 1M Lambda req/mo Always Free + demo HTTP traffic | **$0.00** | **$0.00** |
| **Amazon CloudFront CDN** | Global | 1 TB transfer out / 10M req Always Free | **$0.00** | **$0.00** |
| **TOTAL MONTHLY COST** | **2 Regions** | **90% cheaper than the original $144.51/mo stack** | **~$14.22 / mo** | **~$2.98 / mo** |

> [!TIP]
> * **Why Sleep Mode is ~$2.98/mo:** Because the EC2 host uses an **auto-assigned public IPv4** instead of a static Elastic IP, running `.\sleep.ps1` stops both EC2 compute (`$0.0104/hr`) and Public IPv4 (`$0.005/hr`) billing immediately. Meanwhile, S3, Lambda, CloudFront, API Gateway, EventBridge, and SQS stay online at **$0.00/mo**.
> * **AWS Free Tier:** On a new AWS account (<12 months), `t3.micro`, 12 GB EBS, and its Public IPv4 are covered by Free Tier, reducing even 24/7 running cost to **~$2.02/month** (the 2 KMS keys only).

### 3.2 Ephemeral Usage Cost Examples

| Usage Pattern | Estimated AWS Cost |
|---|---:|
| **2-Hour Live Demo + Sleep** | ~$0.03 active + ~$2.98/mo standing |
| **8-Hour Demo Day + Teardown** | ~$0.15 total ($0.00 lingering) |
| **30 Days in Sleep Mode + 10 Hours Active Demos** | ~$3.13 / month |
| **30 Days Running 24/7** | ~$14.22 / month |

---

## 4. Command Reference & Estimated Execution Times

Every command displays its estimated duration on startup and prints the actual elapsed time upon completion:

| Command | Windows (PowerShell) | Linux / macOS (Bash) | NPM | Estimated Time | Breakdown of Time |
|---|---|---|---|---:|---|
| **Deploy** | `.\deploy.ps1 -AutoApprove` | `./deploy.sh -y` | `npm run deploy` | **~4–6 min** | Lambda zip (<5s) → Terraform init/apply (~2.5–4 min; CloudFront takes ~2.5–3 min, EC2 ~45s) → React build + S3 sync + CloudFront invalidation (~30–45s) → Verify (~15–25s). *Note: EC2 `user_data` Nginx/SSM finishes ~60–90s after EC2 launch.* |
| **Verify** | `.\scripts\verify.ps1` | `./scripts/verify.sh` | `npm run verify` | **~15–25 sec** | 10 AWS CLI checks across `us-east-1` & `us-west-2` (~10–15s) + live `CloudFront -> API -> EventBridge -> SQS -> Lambda -> S3` smoke test (~5–8s). |
| **Sleep** | `.\sleep.ps1` | `./sleep.sh` | `npm run sleep` | **~30–60 sec** | Resolves EC2 instance ID (~2s) → `ec2 stop-instances` + `wait instance-stopped` (~25–55s). |
| **Wakeup** | `.\wakeup.ps1` | `./wakeup.sh` | `npm run wakeup` | **~60–90 sec** | `ec2 start-instances` + `wait instance-running` (~25–40s) → polls AWS SSM until `PingStatus=Online` (~30–50s). |
| **Teardown (Dry-Run)** | `.\teardown.ps1 -DryRun` | `./teardown.sh --dry-run` | `npm run teardown:dryrun` | **~15–20 sec** | Runs `terraform plan -destroy` across both regions (read-only). |
| **Teardown** | `.\teardown.ps1 -Force` | `./teardown.sh --force` | `npm run teardown` | **~4–6 min** | Purges versioned S3 objects & delete markers (~10–15s) → `terraform destroy` (~3–5 min; CloudFront disable + delete takes ~3–4 min) → 2-region residual audit (~10s). |

---

## Step 1: Deploy (`~4–6 minutes`)

### Windows (PowerShell)
```powershell
.\deploy.ps1 -AutoApprove
```

### Linux / macOS / WSL (Bash)
```bash
chmod +x ./deploy.sh ./sleep.sh ./wakeup.sh ./teardown.sh ./scripts/*.sh
./deploy.sh -y
```

### NPM / Make
```bash
npm run deploy -- -AutoApprove
# or
make deploy AUTO_APPROVE=true
```

When deployment completes, note the printed summary:
* **Dashboard & API URL:** `https://<id>.cloudfront.net`
* **ForceGuard VPC ID (`us-east-1`):** `vpc-...`
* **ForceGuard EC2 ID (`us-east-1`):** `i-...`
* **S3 Storage Bucket (`us-west-2`):** `forceguard-tiny-dev-storage-<account>`
* **EventBridge Bus (`us-west-2`):** `forceguard-tiny-dev-event-bus`
* **KMS Pair A ARNs:** `us-west-2` Symmetric AES-256 + `us-east-1` Asymmetric `RSA_2048`

---

## Step 2: ForceGuard Targeting & PQC Upgrade Targets

> For the full AWS account, VPC/subnet CIDR scope, and named domain options (AWS-managed vs. Route 53 Private DNS vs. Custom Domain + ACM), see [FORCEGUARD_SCAN_AND_DOMAIN_GUIDE.md](FORCEGUARD_SCAN_AND_DOMAIN_GUIDE.md).

Configure ForceGuard against both regions (`us-east-1` and `us-west-2`) using the outputs from `terraform output`:

1. **Host Compute Remediation (`us-east-1` via AWS SSM, 0 public SSH ports):**
   * Target VPC: `vpc_id` (`10.0.0.0/16`)
   * Target Instance: `ec2_instance_id` (`t3.micro`, Ubuntu 22.04)
   * Findings to upgrade:
     * OpenSSL 3.0.2 → PQC / `oqs-provider` / `ML-KEM-768`
     * Nginx Port 80 plaintext HTTP → 301 HTTPS redirect + HSTS
     * Nginx Port 443 `TLSv1.2` + `RSA-2048` certificate → `TLSv1.3` + hybrid PQC
     * OpenSSH Port 22 classical KEX → PQC KEX (`mlkem768x25519-sha256` / `sntrup761x25519-sha512`)
     * Node.js HTTP backend on Port 3006 → TLS 1.3
2. **Asymmetric KMS PQC Upgrade (`us-east-1`):**
   * Target Key: `kms_keys.rsa_2048_us_east_1_arn` (`RSA_2048`, `ENCRYPT_DECRYPT`) → migrate to `ML_KEM_768` (`ENCAPSULATE_DECAPSULATE`).
3. **Storage & Message Bus Posture (`us-west-2`):**
   * **S3 Bucket:** Encrypted with KMS Key #1 (`SYMMETRIC_DEFAULT`); starts with `enforce_s3_tls_policy = false` so ForceGuard flags and remediates the missing `aws:SecureTransport = false` Deny policy.
   * **EventBridge + SQS:** Custom Event Bus (`forceguard-tiny-dev-event-bus`) → KMS-encrypted SQS queue + DLQ.
   * **Lambda (`nodejs20.x`):** Upgrade runtime to `nodejs22.x` + `@aws-sdk/aws-crt-client` PQC TLS.
4. **Global Edge Ingress (CloudFront):**
   * Upgrade viewer TLS security policy from default certificate/TLS 1.2 to TLS 1.3 PQC hybrid KEM.

---

## Step 3: Verify (`~15–25 seconds`)

Run at any time to confirm all 2-region resources and the live event pipeline are healthy:
```powershell
# Windows
.\scripts\verify.ps1

# Read-only audit (skip publishing test event)
.\scripts\verify.ps1 -SkipSmokeTest
```
```bash
# Linux / macOS
./scripts/verify.sh
```

Or open the CloudFront Dashboard URL in your browser and click **Publish Test Event** to watch an event travel through `CloudFront -> API Gateway -> Lambda -> EventBridge -> SQS -> Lambda -> S3 (KMS)` live.

---

## Step 4: Sleep & Wakeup Between Demos (`~30–90 seconds`)

Instead of tearing down and redeploying CloudFront every day, use **Sleep** and **Wakeup** to drop your monthly bill from **~$14.22/mo** to **~$2.98/mo** in under a minute:

### Put Stack to Sleep (`~30–60 seconds` → ~$2.98/mo)
```powershell
# Windows
.\sleep.ps1
```
```bash
# Linux / macOS
./sleep.sh
```
* Stops the `us-east-1` `t3.micro` EC2 host and releases its auto-assigned Public IPv4 (`$0.00/hr`).
* CloudFront dashboard, API Gateway, Lambda, S3, and EventBridge/SQS remain **live at $0/mo**.

### Wake Stack Up Before a ForceGuard Demo (`~60–90 seconds` → SSM Online)
```powershell
# Windows
.\wakeup.ps1
```
```bash
# Linux / macOS
./wakeup.sh
```
* Starts the `us-east-1` `t3.micro` EC2 host, waits for `running`, and polls AWS Systems Manager until `PingStatus = Online` so ForceGuard can connect immediately.

---

## Step 5: Complete Teardown & $0.00 Audit (`~4–6 minutes`)

### Preview Destruction (Dry-Run, `~15–20 seconds`)
```powershell
.\teardown.ps1 -DryRun
```

### Execute Full Teardown (`~4–6 minutes`)
```powershell
# Windows (interactive confirmation)
.\teardown.ps1

# Windows (unattended)
.\teardown.ps1 -Force
```
```bash
# Linux / macOS
./teardown.sh --force
```

The teardown script automatically:
1. Drains all objects, versions, and delete markers from the `us-west-2` S3 bucket (`~10–15s`).
2. Executes `terraform destroy -auto-approve` across `us-east-1` and `us-west-2` (`~3–5 min`, mostly CloudFront disable + delete).
3. Audits both regions to verify zero residual EC2, VPC, Lambda, or SQS resources remain.
4. Schedules both KMS CMKs for deletion (7-day window; AWS charges **$0.00** for keys in `PendingDeletion` state).
