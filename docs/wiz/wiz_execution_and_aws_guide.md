# Wiz Execution & AWS Integration Guide
**Target System:** AWS IoT Enterprise Platform (`AWSSample`)  
**Companion Documents:**
- 📄 [WIZ_AUDIT_REPORT.md](file:///c:/MyC/Code/AWSSample/docs/wiz/WIZ_AUDIT_REPORT.md)
- ☁️ [wiz_aws_run_sample.csv](file:///c:/MyC/Code/AWSSample/docs/wiz/wiz_aws_run_sample.csv)
- 💻 [wiz_code_run_sample.csv](file:///c:/MyC/Code/AWSSample/docs/wiz/wiz_code_run_sample.csv)
- 🐍 [transform_wiz_json_to_csv.py](file:///c:/MyC/Code/AWSSample/docs/wiz/transform_wiz_json_to_csv.py)

---

## 1. How Wiz Operates: The "Prompt" vs. "Policy & Scanner" Model

Unlike Mythos (which operates via an open-ended autonomous natural language reasoning prompt), **Wiz** operates through:
1. **Wiz CLI (`wizcli`) & Wiz Code**: Inspects local files, Git repositories, Terraform IaC, Dockerfiles, and package dependencies in developer workstations and CI/CD pipelines.
2. **Wiz Cloud Connector (Agentless AWS Engine)**: Connects to your live AWS account via an IAM cross-account audit role, periodically reading cloud APIs and snapshotting VM volumes out-of-band to inspect running OS packages, kernel releases, and container layers.
3. **Wiz Security Policies & Custom Rules**: The Wiz equivalent of injecting a prompt is binding your scan to a **Wiz Policy** or supplying CLI rule arguments.

---

## 2. Running Wiz on Local Code & Git Repositories (Wiz CLI)

### 2.1 Installation and Authentication
To run Wiz locally or in automated build scripts, install `wizcli`:

```bash
# Windows (PowerShell)
Invoke-WebRequest -Uri "https://downloads.wiz.io/wizcli/latest/wizcli-windows-amd64.exe" -OutFile "$HOME\bin\wizcli.exe"

# Linux / macOS (Bash)
curl -o /usr/local/bin/wizcli https://downloads.wiz.io/wizcli/latest/wizcli-linux-amd64
chmod +x /usr/local/bin/wizcli
```

Authenticate using your Wiz Service Account credentials:
```bash
wizcli auth --id "$WIZ_CLIENT_ID" --secret "$WIZ_CLIENT_SECRET"
```

### 2.2 Target 1: Scan Local Workspace (IaC, Secrets, Dependencies)
Run a full directory scan on the `AWSSample` repository:

```bash
wizcli dir scan \
  --path "c:\MyC\Code\AWSSample" \
  --policy "AWSSample-Strict-Security-Policy" \
  --include-vulns \
  --include-iac \
  --include-secrets \
  --output "docs/wiz/wiz_code_run_sample.csv,csv"
```

### 2.3 Target 2: Scan Terraform Infrastructure as Code (IaC) Specifically
Inspect only the Terraform definitions (`databases`, `security`, `cdn`, `ecs`):

```bash
wizcli iac scan \
  --path "c:\MyC\Code\AWSSample\terraform" \
  --policy "Default IaC Policy" \
  --output "docs/wiz/wiz_iac_report.json,json"
```

### 2.4 Target 3: Scan Built Container Images
Before deploying images to AWS ECR:

```bash
# Scan locally built Telemetry container
docker build -t awssample-telemetry:local services/telemetry-service/

wizcli docker scan \
  --image awssample-telemetry:local \
  --detailed \
  --output "docs/wiz/wiz_container_report.csv,csv"
```

---

## 3. Running Wiz in Remote GitHub Actions CI/CD

To automate Wiz scans on every GitHub pull request, add the following GitHub Actions workflow:

```yaml
# .github/workflows/wiz-security-scan.yml
name: Wiz Security Scan
on:
  push:
    branches: [ main ]
  pull_request:
    branches: [ main ]

jobs:
  wiz-audit:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout Repository
        uses: actions/checkout@v4

      - name: Download Wiz CLI
        run: |
          curl -o wizcli https://downloads.wiz.io/wizcli/latest/wizcli-linux-amd64
          chmod +x wizcli

      - name: Authenticate with Wiz
        run: |
          ./wizcli auth --id ${{ secrets.WIZ_CLIENT_ID }} --secret ${{ secrets.WIZ_CLIENT_SECRET }}

      - name: Scan Repository & IaC
        run: |
          ./wizcli dir scan \
            --path . \
            --policy "AWSSample-CI-Policy" \
            --output "wiz_code_run_sample.csv,csv"

      - name: Upload Wiz Audit Artifacts
        uses: actions/upload-artifact@v4
        with:
          name: wiz-security-report
          path: wiz_code_run_sample.csv
```

---

## 4. Provisioning the Wiz Agentless Audit Role on AWS

Wiz scans live AWS environments **agentlessly**. It reads AWS APIs for cloud posture (CSPM) and creates temporary, out-of-band EBS snapshots to inspect VM disks without running any software agents on your EC2 instances.

### 4.1 Step-by-Step Setup: Execute via AWS CLI or CloudShell

```bash
# -------------------------------------------------------------
# 1. CREATE THE WIZ CROSS-ACCOUNT ROLE WITH EXTERNAL ID
# -------------------------------------------------------------
aws iam create-role \
  --role-name WizAccess-Role \
  --description "Role allowing Wiz agentless security analysis and workload inventory" \
  --assume-role-policy-document '{
    "Version": "2012-10-17",
    "Statement": [{
      "Effect": "Allow",
      "Principal": { "AWS": "arn:aws:iam::174415860573:root" },
      "Action": "sts:AssumeRole",
      "Condition": {
        "StringEquals": {
          "sts:ExternalId": "wiz-external-id-production-us-east-1"
        }
      }
    }]
  }'

# -------------------------------------------------------------
# 2. ATTACH AWS MANAGED READ-ONLY POSTURE POLICIES
# -------------------------------------------------------------
aws iam attach-role-policy --role-name WizAccess-Role --policy-arn arn:aws:iam::aws:policy/SecurityAudit
aws iam attach-role-policy --role-name WizAccess-Role --policy-arn arn:aws:iam::aws:policy/job-function/ViewOnlyAccess

# -------------------------------------------------------------
# 3. ATTACH AGENTLESS WORKLOAD DISK SCANNING PERMISSIONS
# -------------------------------------------------------------
# Wiz needs to create an out-of-band snapshot of EC2 volumes to inspect OS files, packages, and CVEs
aws iam put-role-policy --role-name WizAccess-Role --policy-name WizAgentlessWorkloadScanningPolicy --policy-document '{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowSnapshotCreationAndSharing",
      "Effect": "Allow",
      "Action": [
        "ec2:CreateSnapshot",
        "ec2:CreateSnapshots",
        "ec2:DescribeSnapshots",
        "ec2:ModifySnapshotAttribute",
        "ec2:DeleteSnapshot",
        "ec2:DescribeVolumes",
        "ec2:DescribeInstances"
      ],
      "Resource": "*"
    },
    {
      "Sid": "AllowECRImageLayerInspection",
      "Effect": "Allow",
      "Action": [
        "ecr:GetAuthorizationToken",
        "ecr:BatchCheckLayerAvailability",
        "ecr:GetDownloadUrlForLayer",
        "ecr:GetRepositoryPolicy",
        "ecr:DescribeRepositories",
        "ecr:ListImages",
        "ecr:DescribeImages",
        "ecr:BatchGetImage"
      ],
      "Resource": "*"
    }
  ]
}'

# -------------------------------------------------------------
# 4. ATTACH DATA PROTECTION BOUNDARY (HARD DENY ON CUSTOMER DATA)
# -------------------------------------------------------------
# Strict guardrail ensuring Wiz CANNOT read sensitive database rows, secrets, or decryption keys
aws iam put-role-policy --role-name WizAccess-Role --policy-name WizDataProtectionBoundary --policy-document '{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ExplicitDenySensitiveCustomerData",
      "Effect": "Deny",
      "Action": [
        "dynamodb:GetItem",
        "dynamodb:BatchGetItem",
        "dynamodb:Query",
        "dynamodb:Scan",
        "kms:Decrypt",
        "secretsmanager:GetSecretValue",
        "ssm:GetParameter",
        "ssm:GetParameters",
        "ssm:GetParameterHistory"
      ],
      "Resource": "*"
    }
  ]
}'
```

### 4.2 Verify Role Assumption
Verify that the role can be assumed with STS:
```bash
aws sts assume-role \
  --role-arn "arn:aws:iam::123456789012:role/WizAccess-Role" \
  --role-session-name "WizValidationCheck" \
  --external-id "wiz-external-id-production-us-east-1"
```

---

## 5. How to Inject Custom Policies & Rules in Wiz (The Prompt Equivalent)

In Mythos, instructions are given as plain-text system prompts (`mythos_prompt.md`). In Wiz, you configure custom security policies and classification rules either through **Wiz Custom Configuration Rules (Rego/JSON)** or by specifying policy flags in `wizcli`.

### 5.1 Custom Rule Definition: Classify `NO_CODE_UPGRADE` vs. `CODE_REMEDIATION`
To reproduce the classification logic in Wiz, you can register a custom rule in Wiz Cloud or provide an Open Policy Agent (OPA) / Wiz Rule configuration:

```json
{
  "rule_name": "Classify-Remediation-Path-AWSSample",
  "description": "Tag findings with NO_CODE_UPGRADE when fixed version is available in package manager",
  "logic": {
    "when": "Vulnerability.FixedVersion != null && Vulnerability.AssetType in ['ContainerImage', 'OSPackage', 'Dependency']",
    "then": {
      "tag": "RemediationType:NO_CODE_UPGRADE",
      "action": "NotifyEngineeringSlack"
    }
  }
}
```

### 5.2 Injecting Policies via `wizcli` CLI Arguments
When running the Wiz CLI, pass your customized policy using `--policy`:
```bash
wizcli dir scan \
  --path . \
  --policy "AWSSample-Strict-Security-Policy" \
  --rule-tag "RemediationType=NO_CODE_UPGRADE" \
  --rule-tag "TargetEnvironment=AWSSample" \
  --output "docs/wiz/wiz_code_run_sample.csv,csv"
```

---

## 6. How Output Formatting is Provided to Wiz

In Mythos, the output schema is instructed using natural language instructions in a system prompt (`Output your final report using exactly these 21 header columns: ...`).

In **Wiz**, because it is an automated enterprise security engine rather than an LLM prompt engine, output formats are specified through **CLI flags, API queries, or report export templates**.

### 6.1 Commands to Run Wiz and Export Raw JSON Directly

The native `--output` flag in `wizcli` allows exporting full machine-readable JSON containing all findings, CVEs, package versions, and line coordinates:

#### A. Fresh Scan of Local Code & Dependencies (SCA, Secrets, IaC)
```bash
wizcli dir scan \
  --path "c:\MyC\Code\AWSSample" \
  --policy "AWSSample-Strict-Security-Policy" \
  --include-vulns \
  --include-iac \
  --include-secrets \
  --output "docs/wiz/scan_raw.json,json"
```

#### B. Fresh Scan of Terraform IaC Only
```bash
wizcli iac scan \
  --path "c:\MyC\Code\AWSSample\terraform" \
  --policy "Default IaC Policy" \
  --output "docs/wiz/iac_raw.json,json"
```

#### C. Fresh Scan of Container Image
```bash
wizcli docker scan \
  --image awssample-telemetry:latest \
  --detailed \
  --output "docs/wiz/container_raw.json,json"
```

---

### 6.2 Commands to Export JSON from an ALREADY EXISTING Run

If a scan was already executed previously (e.g. in a CI/CD build or on Wiz Cloud), you do not need to re-run the scan. You can retrieve the complete raw JSON findings using any of the three methods below:

#### Method A: Via Wiz CLI (`wizcli scan get`)
Every CLI scan outputs a unique `SCAN_ID` (e.g. `scan-f8a12b3c-4d5e`). You can download the JSON results of that completed run anytime:

```bash
# Retrieve full JSON results of an existing scan ID
wizcli scan get \
  --id "<SCAN_ID>" \
  --output "docs/wiz/past_scan.json,json"

# Example:
wizcli scan get \
  --id "scan-7e12f0a1-89bc" \
  --output "docs/wiz/past_scan.json,json"
```

#### Method B: Via Wiz GraphQL API (`curl`) for Cloud & Historical Runs
You can query any historical CI/CD scan or live AWS inventory finding directly from Wiz's cloud backend:

```bash
# 1. Fetch JSON findings for a specific past scan ID:
curl -s -X POST "https://api.wiz.io/graphql" \
  -H "Authorization: Bearer $WIZ_AUTH_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "query": "query GetPastScan($id: ID!) { scan(id: $id) { id status completedAt findings { id severity findingType resource { id name type } vulnerability { name cveId fixedVersion epssScore hasExploit } location { path line } } } }",
    "variables": { "id": "<SCAN_ID>" }
  }' \
  -o "docs/wiz/past_scan.json"

# 2. Fetch live AWS environment findings across the AWS account:
curl -s -X POST "https://api.wiz.io/graphql" \
  -H "Authorization: Bearer $WIZ_AUTH_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "query": "query GetAwsInventoryFindings { vulnerabilityFindings(filter: { cloudPlatform: [AWS], severity: [CRITICAL, HIGH, MEDIUM] }, first: 100) { nodes { id severity remediation { fixedVersion advice } vulnerableAsset { id name operatingSystem } vulnerability { name cveId epssScore hasExploit } } } }"
  }' \
  -o "docs/wiz/aws_live_scan.json"
```

#### Method C: Via Wiz Web Console UI
1. Log into your Wiz Portal (`https://app.wiz.io`).
2. Go to **Scans & CI/CD** (or **Vulnerabilities > Findings**).
3. Click on the past scan record.
4. Click **Download / Export** in the top right corner and choose **JSON**.
5. Save the file as `scan_raw.json` in `docs/wiz/`.

---

### 6.3 Transforming Raw JSON to the Project 21+3 Column CSV

Once you have your raw JSON (from a fresh run or an existing run), use the included Python utility [transform_wiz_json_to_csv.py](file:///c:/MyC/Code/AWSSample/docs/wiz/transform_wiz_json_to_csv.py) to convert it into the standardized schema.

#### Convert Code / Git / CI/CD Scan JSON:
```bash
python docs/wiz/transform_wiz_json_to_csv.py \
  --input "docs/wiz/scan_raw.json" \
  --output "docs/wiz/wiz_code_run_sample.csv" \
  --mode code
```

#### Convert Live AWS Cloud Run JSON:
```bash
python docs/wiz/transform_wiz_json_to_csv.py \
  --input "docs/wiz/aws_live_scan.json" \
  --output "docs/wiz/wiz_aws_run_sample.csv" \
  --mode aws
```

#### Script Features:
- Handles nested structures from `wizcli dir scan`, `wizcli docker scan`, and Wiz Cloud GraphQL API responses.
- Automatically maps findings to the **21 core columns** matching the Mythos report, plus the 3 high-value Wiz columns (`network_exposure`, `attack_path_toxic_combination`, `cisa_kev_epss`).
- Categorizes each finding's `remediation_type` into `NO_CODE_UPGRADE`, `CODE_REMEDIATION`, or `INFRA_CONFIG`.


