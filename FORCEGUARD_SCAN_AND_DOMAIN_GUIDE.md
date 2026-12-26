# ForceGuard Tiny — Scanning Scope (Accounts & Subnets) & Named Domains Guide

This guide documents **which AWS accounts, regions, VPCs, and subnets ForceGuard needs to scan**, and **how named domains work** (both the free AWS-managed domains included out of the box and optional custom domain upgrades).

---

## 1. AWS Accounts, Regions, VPCs & Subnets for ForceGuard

ForceGuard scans **1 AWS account**, **2 AWS regions**, and **1 VPC / 1 subnet**. Everything in the second region (`us-west-2`) is serverless and has no VPC or subnets.

### 1.1 Target AWS Account
* **1 AWS Account:** Whichever AWS account is authenticated when you run `.\deploy.ps1` / `./deploy.sh`. Both `us-east-1` and `us-west-2` resources are deployed inside this single account.
* Retrieve your 12-digit Account ID:
  ```powershell
  aws sts get-caller-identity --query Account --output text
  ```

### 1.2 Target Regions, VPC & Subnet Matrix

| Region | VPC Name & CIDR | Subnet Name & CIDR | AZ | Scan Type & Targets |
|---|---|---|---|---|
| **`us-east-1`** *(Primary)* | `forceguard-tiny-dev-vpc`<br/>**`10.0.0.0/16`** | `forceguard-tiny-dev-public-subnet`<br/>**`10.0.1.0/24`** | `us-east-1a` | **Network + SSM Host Scan:**<br/>• Ubuntu 22.04 `t3.micro` EC2 (`forceguard-tiny-dev-host`)<br/>• Ports `22` (OpenSSH), `80` (Nginx HTTP), `443` (Nginx TLS 1.2 `RSA-2048`), `3006` (Node.js API)<br/>**AWS Control-Plane Scan:**<br/>• KMS Key #2 (`RSA_2048` → `ML_KEM_768` PQC target)<br/>• CloudFront Global CDN (TLS viewer policy) |
| **`us-west-2`** *(Secondary)* | **None** *(0 VPCs)* | **None** *(0 Subnets)* | — | **AWS Control-Plane / CSPM Scan Only (Serverless):**<br/>• S3 bucket (`forceguard-tiny-dev-storage-<account>`)<br/>• KMS Key #1 (`SYMMETRIC_DEFAULT` AES-256)<br/>• EventBridge Custom Bus + SQS Queue & DLQ<br/>• AWS Lambda (`nodejs20.x`) + API Gateway HTTP API |

> [!IMPORTANT]
> In `us-east-1`, **ignore the AWS Default VPC (`172.31.0.0/16`)** — nothing from `forceguard-tiny` runs there. Only scan **`10.0.0.0/16`** / **`10.0.1.0/24`**.

### 1.3 Retrieving Live IDs After Deployment

```powershell
# VPC ID, EC2 SSM Instance ID, Private IP, CloudFront URL, S3, EventBridge, KMS ARNs:
cd terraform\environments\dev
terraform output

# Exact Subnet ID in us-east-1:
aws ec2 describe-subnets `
  --region us-east-1 `
  --filters "Name=tag:Project,Values=forceguard-tiny" `
  --query "Subnets[*].{SubnetId:SubnetId,VpcId:VpcId,CIDR:CidrBlock,AZ:AvailabilityZone}" `
  --output table
```

---

## 2. Named Domains (Instead of Raw IPs)

### 2.1 Free AWS-Managed Named Domains Included Out of the Box ($0.00/mo)

You already receive AWS-managed DNS hostnames for every component without paying extra:

| Component | Automatically Assigned Domain Name | Stable Across `sleep` / `wakeup`? |
|---|---|---|
| **Web Dashboard + API (CloudFront)** | `https://<id>.cloudfront.net` (`terraform output cloudfront_url`) | **Yes** (permanent) |
| **Serverless API (API Gateway)** | `https://<id>.execute-api.us-west-2.amazonaws.com` (`terraform output api_gateway_url`) | **Yes** (permanent) |
| **EC2 Host (Private VPC DNS)** | `ip-10-0-1-xx.ec2.internal` *(enabled via `enable_dns_hostnames = true`)* | **Yes** (private IP never changes) |
| **EC2 Host (Public DNS)** | `ec2-x-x-x-x.compute-1.amazonaws.com` | **No** (auto-assigned public IPv4 changes on wakeup) |

---

### 2.2 Optional Custom Named Domain Upgrades

#### Option A: Private Named Domain Inside VPC — **+$0.50 / month** *(No domain purchase required)*
Provision an **Amazon Route 53 Private Hosted Zone** (e.g., `forceguard-tiny.internal`) attached to `forceguard-tiny-dev-vpc` (`10.0.0.0/16`) with an `A` record:
* `gateway.forceguard-tiny.internal` → EC2 Private IP (`10.0.1.x`)

**Benefits for ForceGuard:**
* Private IP never changes across `sleep` and `wakeup`, so the DNS name is always valid.
* Matches the Nginx `server_name` and self-signed certificate CN (`forceguard-tiny-dev.internal`), enabling clean hostname-based TLS scanning inside the VPC.
* **Extra Cost:** **$0.50/month** (1 Route 53 Private Hosted Zone).

#### Option B: Public Custom Domain (e.g., `demo.yourdomain.com`) — **+$0.00 to $0.50 / month**
If you own a public domain (or register one for ~$10–$14/year):
1. **CloudFront Dashboard & API (`demo.yourdomain.com`):**
   * Request a **free** public SSL/TLS certificate in **AWS Certificate Manager (ACM)** in **`us-east-1`** (**$0.00**).
   * Attach the ACM certificate and `aliases = ["demo.yourdomain.com"]` to the CloudFront distribution in `terraform/modules/frontend/main.tf`.
   * Point `demo.yourdomain.com` to `<id>.cloudfront.net` using a `CNAME` (external DNS like Cloudflare/GoDaddy = **$0.00/mo**) or a Route 53 `ALIAS` record (**$0.50/mo** hosted zone).
   * **ForceGuard Benefit:** A custom domain + ACM certificate unlocks CloudFront's explicit `minimum_protocol_version` (e.g., start at `TLSv1.2_2021` and let ForceGuard upgrade it to TLS 1.3 PQC).
2. **Optional Public Subdomain for the EC2 Host (`host.yourdomain.com`):**
   * To preserve **~$2.98/mo Sleep Mode** (avoiding a $3.65/mo idle Elastic IP), configure `scripts/wakeup.ps1` / `scripts/wakeup.sh` to update a Route 53 `A` record (`host.yourdomain.com`) with the fresh auto-assigned Public IPv4 on wakeup.

---

### 2.3 Named Domain Cost Comparison

| Option | Resulting Hostnames | Extra Monthly Cost |
|---|---|---:|
| **Default (Current Setup)** | `https://<id>.cloudfront.net` + `ip-10-0-1-xx.ec2.internal` | **$0.00** |
| **Option A: Private VPC DNS** | `gateway.forceguard-tiny.internal` (inside `10.0.0.0/16`) | **+$0.50 / mo** |
| **Option B: Public Custom Domain + ACM** | `https://demo.yourdomain.com` (+ optional `host.yourdomain.com` updated on wakeup) | **$0.00–$0.50 / mo** *(+ domain registrar ~$12/yr)* |
