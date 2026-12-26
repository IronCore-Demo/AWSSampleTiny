# ForceGuard Tiny — Scripts Reference & Estimated Times

All scripts support both **Windows (PowerShell 5.1 / pwsh 7+)** and **Linux / macOS / WSL (Bash)**, targeting the 2-region stack (`us-east-1` + `us-west-2`).

| Script | Purpose | Estimated Time | Monthly Cost After |
|---|---|---:|---:|
| `deploy.ps1` / `deploy.sh` | Zip Lambda, run 2-region Terraform, build & upload React UI to S3 `/web/`, invalidate CloudFront, run verification | **~4–6 min** | ~$14.22/mo |
| `verify.ps1` / `verify.sh` | Check all `us-east-1` & `us-west-2` resources, SSM Online status, KMS Pair A, and run EventBridge → SQS → Lambda → S3 smoke test | **~15–25 sec** | — |
| `sleep.ps1` / `sleep.sh` | Stop `us-east-1` `t3.micro` EC2 host & release Public IPv4 (keeps serverless tier online) | **~30–60 sec** | **~$2.98/mo** |
| `wakeup.ps1` / `wakeup.sh` | Start `us-east-1` `t3.micro` EC2 host and wait until AWS SSM reports `Online` | **~60–90 sec** | ~$14.22/mo |
| `teardown.ps1` / `teardown.sh` | Empty versioned `us-west-2` S3 bucket, run `terraform destroy`, audit both regions | **~4–6 min** | **$0.00/mo** |
| `run.js` | Cross-platform Node wrapper invoked by `npm run deploy\|verify\|sleep\|wakeup\|teardown` | — | — |
