# ForceGuard Tiny — 2-Region Low-Cost AWS PQC Upgrade Demo

A lightweight, 2-region AWS reference project (**`us-east-1` + `us-west-2`**) designed specifically to demonstrate **ForceGuard** cloud discovery and end-to-end **Post-Quantum Cryptography (PQC)** remediation at **~$14.22/month (24/7)** — or **~$2.98/month** in **Sleep Mode** (90% cheaper than the original $144+/month multi-tier stack).

---

## 2-Region Architecture

```text
┌──────────────────────────────────────────────────────────────────────────────────┐
│ ForceGuard Tiny (2 AWS Regions, Zero NAT Gateways, 2 KMS Keys Total)            │
│                                                                                  │
│  ┌───────────────────────────────────────┐  ┌──────────────────────────────────┐ │
│  │ Region 1: us-east-1                   │  │ Region 2: us-west-2              │ │
│  │ Host Compute, Edge & Asymmetric KMS   │  │ Storage, Bus & Serverless        │ │
│  │  • Lightweight VPC (10.0.0.0/16)      │  │  • S3 Bucket (/web + /artifacts) │ │
│  │  • 1 Public Subnet + IGW (0 NAT GWs)  │  │  • EventBridge Custom Event Bus  │ │
│  │  • Ubuntu 22.04 EC2 (t3.micro, SSM)   │──┼─►• SQS Queue + DLQ (KMS AES-256) │ │
│  │    - Nginx HTTP:80 & TLS 1.2 RSA-2048 │  │  • AWS Lambda (nodejs20.x)       │ │
│  │    - OpenSSL 3.0.2 + OpenSSH + Node   │  │  • API Gateway (HTTP API)        │ │
│  │  • KMS Key #2: RSA_2048 (PQC Target)  │◄─┼──• KMS Key #1: SYMMETRIC AES-256 │ │
│  │  • CloudFront Global CDN (OAC + API)  │──┼─►  Serves /web & /api/*          │ │
│  └───────────────────────────────────────┘  └──────────────────────────────────┘ │
└──────────────────────────────────────────────────────────────────────────────────┘
```

---

## Cost Summary (`us-east-1` + `us-west-2`, On-Demand)

| Mode | Active AWS Components | Estimated Monthly Cost |
|---|---|---:|
| **Active (24/7)** | EC2 `t3.micro` + 12 GB EBS + Auto IPv4 + 2 KMS keys + S3 + Lambda + EventBridge/SQS + CloudFront + API GW | **~$14.22 / mo** *(~$0.019 / hr)* |
| **Sleep Mode (`./sleep.ps1`)** | EC2 & Auto Public IPv4 stopped ($0/hr); EBS (12 GB) + 2 KMS keys + serverless stack online | **~$2.98 / mo** |
| **Teardown (`./teardown.ps1`)** | All resources destroyed; KMS keys in 7-day `PendingDeletion` ($0 billed) | **$0.00 / mo** |

---

## Commands & Estimated Execution Times

| Action | Windows (PowerShell) | Linux / macOS (Bash) | NPM | Estimated Time | What It Does |
|---|---|---|---|---:|---|
| **Deploy** | `.\deploy.ps1 -AutoApprove` | `./deploy.sh -y` | `npm run deploy` | **~4–6 min** | Packages Lambda, applies 2-region Terraform (~2.5–4 min), builds & syncs React UI to S3 + CloudFront (~30–45s), runs verification (~15–25s) |
| **Verify** | `.\scripts\verify.ps1` | `./scripts/verify.sh` | `npm run verify` | **~15–25 sec** | Audits all `us-east-1` & `us-west-2` resources, SSM status, KMS Pair A, and runs a live `CloudFront -> API -> EventBridge -> SQS -> Lambda -> S3` smoke test |
| **Sleep** | `.\sleep.ps1` | `./sleep.sh` | `npm run sleep` | **~30–60 sec** | Stops the `us-east-1` `t3.micro` EC2 host & releases Public IPv4 (drops cost to **~$2.98/mo**; keeps S3/Lambda/EventBridge/CloudFront online) |
| **Wakeup** | `.\wakeup.ps1` | `./wakeup.sh` | `npm run wakeup` | **~60–90 sec** | Starts the `t3.micro` EC2 host, waits for `running`, and polls AWS SSM until `PingStatus=Online` for ForceGuard |
| **Teardown (Dry-Run)** | `.\teardown.ps1 -DryRun` | `./teardown.sh --dry-run` | `npm run teardown:dryrun` | **~15–20 sec** | Previews Terraform destruction plan without deleting any resources |
| **Teardown** | `.\teardown.ps1 -Force` | `./teardown.sh --force` | `npm run teardown` | **~4–6 min** | Drains versioned S3 bucket (~10–15s), runs `terraform destroy` (~3–5 min, mostly CloudFront delete), and audits both regions for **$0.00** residuals |

---

## ForceGuard PQC Upgrade Demo Targets Included

1. **Host Compute (`us-east-1` EC2 `t3.micro` via AWS SSM, zero public SSH):**
   * Ubuntu 22.04 + OpenSSL 3.0.2
   * Nginx HTTP Port 80 (plaintext) + HTTPS Port 443 (`TLSv1.2`, classical `RSA-2048` cert)
   * OpenSSH Port 22 (internal VPC only, classical KEX)
   * Node.js legacy HTTP API on Port 3006
2. **KMS Pair A (2 CMKs across 2 regions):**
   * **Key #1 (`us-west-2`):** `SYMMETRIC_DEFAULT` (AES-256) encrypting S3 + SQS
   * **Key #2 (`us-east-1`):** `RSA_2048` (`ENCRYPT_DECRYPT`) — primary target for PQC migration (`RSA_2048` -> `ML_KEM_768`)
3. **Storage (`us-west-2` S3):** KMS-encrypted bucket with `enforce_s3_tls_policy = false` initially so ForceGuard detects and remediates missing `aws:SecureTransport` deny policy.
4. **Message Bus & Serverless (`us-west-2` EventBridge + SQS + Lambda):** `nodejs20.x` Lambda + EventBridge Custom Bus -> KMS-encrypted SQS Queue + DLQ -> Lambda -> S3.
5. **Edge Service (Global CloudFront + `us-west-2` HTTP API):** Default CloudFront TLS viewer policy ready for TLS 1.3 PQC upgrade.

See [AWS_INSTALLATION_AND_OPERATIONS_GUIDE.md](AWS_INSTALLATION_AND_OPERATIONS_GUIDE.md) for the complete installation, cost, timing, and operations runbook, and [FORCEGUARD_SCAN_AND_DOMAIN_GUIDE.md](FORCEGUARD_SCAN_AND_DOMAIN_GUIDE.md) for AWS account/subnet scanning scope and named domain options.
