# Wiz Cloud Security & Code Posture Audit Report
**Target Environment:** AWS IoT Enterprise Platform (`AWSSample`)  
**Deployment Region:** `us-east-1` (ECS Fargate, Aurora PG 16, ElastiCache Redis, IoT Core, ESP32 Fleet)  
**Sample CSV Exports:**
- ☁️ **Live AWS Run:** [wiz_aws_run_sample.csv](file:///c:/MyC/Code/AWSSample/docs/wiz/wiz_aws_run_sample.csv)
- 💻 **Source Code & IaC Run (Wiz CLI):** [wiz_code_run_sample.csv](file:///c:/MyC/Code/AWSSample/docs/wiz/wiz_code_run_sample.csv)  
**Execution & Setup Guide:** [wiz_execution_and_aws_guide.md](file:///c:/MyC/Code/AWSSample/docs/wiz/wiz_execution_and_aws_guide.md)  
**JSON-to-CSV Transformation Utility:** [transform_wiz_json_to_csv.py](file:///c:/MyC/Code/AWSSample/docs/wiz/transform_wiz_json_to_csv.py)  

---

## 1. Executive Summary: Wiz Platform Capabilities vs. Mythos

This document provides the security audit report and inventory for the `AWSSample` project generated using **Wiz** (the Cloud-Native Application Protection Platform - CNAPP), covering both **Wiz Cloud Agentless Scanning** and **Wiz Code / Wiz CLI (`wizcli`)**.

The report structure and CSV outputs closely mirror the schema developed for **Mythos**, enabling direct 1:1 cross-comparison.

### 1.1 Remediation Classification Model
Findings are categorized using the exact remediation classification model:
1. **`NO_CODE_UPGRADE`**: Isolated to base container images, third-party libraries (npm), or managed database/kernel engine versions. **Zero application code changes needed**—resolved by updating package manifests or container tags.
2. **`CODE_REMEDIATION`**: Insecure code constructs, cleartext transmission flags, or unsafe client configurations requiring application source edits.
3. **`INFRA_CONFIG`**: Infrastructure as Code (Terraform) or live AWS configurations (Security Groups, IAM policies, S3 bucket settings).

---

## 2. Capabilities Comparison: Wiz vs. Mythos

To provide complete transparency, the table below outlines what information Wiz discovers, what **additional capabilities** Wiz provides over Mythos, and where Wiz has **inherent limitations** compared to an autonomous reasoning engine like Mythos.

| Capability / Inspection Area | Mythos (Autonomous AI/Reverser) | Wiz (CNAPP / Agentless & Wiz Code) | Status in Wiz & Notes |
| :--- | :--- | :--- | :--- |
| **AWS Cloud Posture (CSPM)** | Supported via IAM Read Role | Native Core Capability | **Identical / Enhanced in Wiz:** Wiz maps all AWS resources, configurations, and IAM relationships continuously. |
| **Agentless Workload Scanning** | Simulated via API & Host checks | Native Core Capability (EBS snapshotting) | **Native in Wiz:** Wiz automatically snapshots EC2 disks out-of-band, detecting OS packages, CVEs, and secrets with zero runtime agent overhead. |
| **Container & Base Image Scanning** | Static Dockerfile & live inspect | Native Core Capability (ECR & Wiz CLI) | **Identical in Wiz:** Detects base image vulnerabilities (e.g., `node:20-alpine` HTTP/2 flood CVE-2024-27983). |
| **Software Composition Analysis (SCA)** | Manifest parsing & AST call-graph | Native Core Capability (Wiz Code & SBOM) | **Identical in Wiz:** Detects vulnerable npm libraries (`fastify`, `ioredis`, `pg`) and advises target fixed versions. |
| **IaC Security (Terraform / CloudFormation)** | HCL static parser | Native Core Capability (`wizcli iac scan`) | **Identical in Wiz:** Flags insecure parameters (e.g. PostgreSQL 16.2 engine version, permissive Security Groups). |
| **Attack Paths & "Toxic Combinations"** | Documented in narrative notes | **Proprietary Wiz Security Graph** | 🌟 **ADDITIONAL IN WIZ:** Wiz automatically correlates public internet exposure (ALB), CVEs, and high-privilege IAM roles into single exploitable attack paths. |
| **CISA KEV & EPSS Scoring** | Public CVE text mapping | **Native Threat Intelligence** | 🌟 **ADDITIONAL IN WIZ:** Wiz enriches every CVE with Exploit Prediction Scoring (EPSS) and CISA Known Exploited Vulnerability flags. |
| **Data Security Posture (DSPM)** | Structural DB identification | **Native Data Scanning** | 🌟 **ADDITIONAL IN WIZ:** Wiz inspects data stores (S3, RDS) for unencrypted sensitive data (PII, tokens, private keys). |
| **Custom Code Logic & Concurrency Flaws** | High (Deep semantic AST reasoning) | **NOT AVAILABLE in Wiz** | ⚠️ **LIMITATION IN WIZ:** Wiz does **not** perform deep semantic AST analysis to detect algorithmic race conditions or cache stampedes (e.g. `MYTH-002` in `server.ts`). Requires specialized SAST or AI reasoning. |
| **Bare-Metal IoT / Embedded Firmware** | Deep (Xtensa C11 / FreeRTOS disassembly) | **NOT AVAILABLE in Wiz** | ⚠️ **LIMITATION IN WIZ:** Wiz is an enterprise Cloud & K8s security platform. It does **not** decompile or inspect bare-metal microcontroller ROMs, stripped Xtensa ELF firmware (`.bin`), or FreeRTOS heap memory. |
| **ECS Fargate Host Kernel Introspection** | Simulated host inspect | **NOT AVAILABLE in Wiz (Platform Limitation)** | ⚠️ **LIMITATION IN WIZ:** In AWS ECS Fargate, AWS strictly abstracts the host hypervisor. Wiz scans the container filesystem in ECR, but **cannot inspect the underlying AWS-managed Fargate host kernel modules (`lsmod`)**. (Wiz *does* inspect host kernels on EC2 instances). |

---

## 3. Findings Matrix: Cross-Target Wiz Inventory

> [!NOTE]
> - **In Live AWS Scans:** `resource_identifier` reflects the live AWS ARN (`arn:aws:...`).
> - **In Wiz Code Scans:** `resource_identifier` reflects the IaC Terraform resource or repository file path.
> - **Wiz Additional Columns:** Includes **Network Exposure**, **Toxic Combinations / Attack Path**, and **CISA KEV / EPSS**.

| Finding ID | Target Tier | Resource Identifier (ARN / IaC) | Culprit Component | Remediation Type | Known CVE / Rule | Target Fixed Version | Severity | Network Exposure | Wiz Security Graph & Analysis Notes |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **WIZ-001** | Microservices (ECS) | `arn:aws:ecs:us-east-1:...:task/auth-user-01` *[services/common/persistent-db-pool.ts]* | `persistent-db-pool.ts` | **`CODE_REMEDIATION`** | Wiz Rule: Insecure TLS Validation (CWE-295) | Set `rejectUnauthorized: true` with RDS CA | **HIGH** | VPC Private | **Insecure Database TLS:** Task connects to Aurora PostgreSQL with disabled TLS certificate verification. Vulnerable to VPC MitM. Requires source code change. |
| **WIZ-002** | Microservices (ECS) | `arn:aws:ecs:...:task-definition/iot-telemetry:14` *[services/telemetry-service/Dockerfile:1]* | `node:20-alpine` (Base Image) | **`NO_CODE_UPGRADE`** | **CVE-2024-27983**, **CVE-2024-27982** | `node:20.18.0-alpine` | **HIGH** | ⚠️ **INTERNET EXPOSED** (via ALB) | 💥 **TOXIC COMBINATION:** Publicly accessible container running unpatched Node.js HTTP/2 continuation flood DoS. **ZERO CODE CHANGES NEEDED:** Bump Dockerfile base tag. EPSS: 0.84. |
| **WIZ-003** | Microservices (ECS) | `arn:aws:ecs:...:task-definition/iot-telemetry:14` *[services/telemetry-service/package.json:15]* | `fastify@4.26.0` (Library) | **`NO_CODE_UPGRADE`** | **CVE-2024-34069**, **GHSA-455w-c45v-86rg** | `fastify@^4.28.1` | **MEDIUM** | ⚠️ **INTERNET EXPOSED** (via ALB) | **ReDoS Vulnerability:** Fastify content-type parser vulnerability. **ZERO CODE CHANGES NEEDED:** Run `npm update fastify` or update `package.json`. |
| **WIZ-004** | Microservices (ECS) | `arn:aws:ecs:...:task-definition/iot-telemetry:14` *[services/common/package.json:12]* | `ioredis@5.3.2` (Library) | **`NO_CODE_UPGRADE`** | **GHSA-jh4x-4rmp-9v9w** | `ioredis@>=5.4.1` | **LOW** | VPC Private | **Connection State Desync:** Reconnect loop in Redis cluster failover. **ZERO CODE CHANGES NEEDED:** Bump dependency in `package.json`. |
| **WIZ-005** | Host / EC2 Bastion | `arn:aws:ec2:us-east-1:...:instance/i-0a1b2c3d` | Linux Kernel `6.1.72` (`nf_conntrack`) | **`NO_CODE_UPGRADE`** | **CVE-2024-1086** (CISA KEV) | Kernel `6.1.84-99.169.amzn2023` | **CRITICAL** | ⚠️ **INTERNET EXPOSED** (SSH / SSM) | 💥 **TOXIC COMBINATION & ATTACK PATH:** Internet-reachable bastion host with Netfilter LPE flaw and an IAM Instance Profile granting EC2/RDS read access. **ZERO CODE CHANGES NEEDED:** Run `dnf update kernel -y && reboot`. |
| **WIZ-006** | Cloud Database | `arn:aws:rds:us-east-1:...:cluster-pg:iot-platform` *[terraform/modules/databases/main.tf:930]* | Aurora PostgreSQL Engine 16.2 | **`NO_CODE_UPGRADE`** | **CVE-2024-4317** | Aurora PostgreSQL 16.3+ | **MEDIUM** | VPC Private | **Database Privilege Escalation:** PostgreSQL view owner security flaw. **ZERO CODE CHANGES NEEDED:** Bump `engine_version = "16.3"` in Terraform. |
| **WIZ-007** | Cloud Network | `arn:aws:ec2:us-east-1:...:security-group/sg-0a1b` *[terraform/modules/security/main.tf:438]* | ICMP Security Group Rule | **`INFRA_CONFIG`** | Wiz Rule: Unrestricted Internal ICMP Sweep | Set `enable_internal_network_scan = false` | **LOW** | VPC Internal | **Network Reconnaissance:** Overly permissive ICMP rule allows internal subnet scanning. Update variable in `terraform.tfvars`. |
| **WIZ-008** | Cloud Identity (IAM) | `arn:aws:iam::123456789012:role/TelemetryTaskExecutionRole` | ECS Task IAM Role Policy | **`INFRA_CONFIG`** | Wiz Rule: Overly Permissive IAM Policy | Restrict to specific DynamoDB table ARN | **MEDIUM** | VPC Private | 🌟 **WIZ IAM CIEM FINDING:** IAM policy contains `dynamodb:*` across all resources instead of least-privilege resource scoping. Restrict in Terraform IAM module. |
| **WIZ-009** | Cloud Storage | `arn:aws:s3:::awssample-web-portal-frontend` *[terraform/modules/cdn/main.tf]* | S3 Bucket Configuration | **`INFRA_CONFIG`** | Wiz Rule: S3 Bucket Missing Strict TLS 1.2+ Policy | Add `aws:SecureTransport` bucket policy | **LOW** | CloudFront Origin | 🌟 **WIZ DSPM FINDING:** S3 bucket hosting web portal does not enforce HTTPS only via bucket policy condition. Remediate in Terraform. |
| **WIZ-NA-01** | Edge Device (Firmware) | `DEV-ESP32-001` (ESP32 Xtensa Bare-Metal) | Embedded Firmware Binary / RTOS | **`N/A`** | Unsupported Asset Type | Deploy OTA via IoT Core | **N/A** | IoT mTLS | ⚠️ **UNSUPPORTED IN WIZ:** Wiz does not support bare-metal microcontroller firmware binary disassembly or FreeRTOS heap inspection. (Detected by Mythos). |
| **WIZ-NA-02** | Microservices (ECS) | `server.ts` (telemetry caching logic) | Bespoke Concurrency Logic | **`N/A`** | Unsupported Check Type (CWE-400) | Implement cache deduplication in code | **N/A** | VPC Private | ⚠️ **UNSUPPORTED IN WIZ:** Wiz does not detect algorithmic cache stampedes or missing application mutex locks in custom TypeScript. (Detected by Mythos). |

---

## 4. Key Differences in Report Data Columns

1. **Parity Columns:** The 21 standard columns from the Mythos CSV schema (`finding_id`, `target_tier`, `resource_identifier`, `os_environment`, `kernel_modules`, `tech_stack`, `installed_libraries`, `data_stores`, `vulnerable_component`, `component_type`, `remediation_type`, `known_cve_advisories`, `target_fixed_version`, `file_path`, `line_number`, `is_precompiled`, `is_stripped`, `code_snippet`, `finding_category`, `severity`, `wiz_analysis_notes`) are 100% supported.
2. **Additional Wiz Columns:**
   - `network_exposure`: Indicates exposure tier (`INTERNET_EXPOSED`, `VPC_INTERNAL`, `ISOLATED`).
   - `attack_path_toxic_combination`: Highlights high-risk multi-vector attack paths (e.g. Public IP + Unpatched CVE + High IAM Privilege).
   - `cisa_kev_epss`: Integrates CISA Known Exploited Vulnerabilities status and EPSS exploit probability scores.
3. **Data Availability Limitations:**
   - `kernel_modules`: Accurately enumerated on **EC2 instances** via agentless disk inspection. For **ECS Fargate**, set to `N/A (Managed AWS Fargate Hypervisor - Host Kernel Inaccessible)` due to AWS serverless abstraction.
   - `is_stripped` / `is_precompiled`: Wiz inspects container layers and ELF binaries, but does not provide binary disassembly or DWARF symbol analysis for proprietary embedded binaries.
