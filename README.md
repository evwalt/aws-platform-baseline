# AWS Platform Baseline

`aws-platform-baseline` uses Terraform to establish a security and operations baseline for a single AWS account. It combines audit logging, detective controls, a private workload network managed through Systems Manager, backups, and cost alerts.

## Overview

- **Audit logging** uses a multi-region CloudTrail trail with log file validation. CloudTrail writes to a versioned, private S3 bucket encrypted with a customer-managed KMS key with rotation enabled. Logs also stream to CloudWatch Logs.
- **Alarms** use CIS-style metric filters for root account use, unauthorized API calls, console logins without MFA, IAM policy changes, CloudTrail changes, and security group changes. Each alarm publishes to an encrypted SNS topic.
- **Detective controls** include an AWS Config recorder for all resource types with 22 managed rules, GuardDuty, and Security Hub with the AWS Foundational Security Best Practices standard.
- **Patching** runs a daily Patch Manager scan association. A weekly maintenance window installs patches and reboots the instance if needed.
- **Backup and disaster recovery** use a DynamoDB table with point-in-time recovery and a customer-managed key. An AWS Backup plan runs daily and retains backups in a dedicated encrypted vault for 35 days. `scripts/restore_test.sh` times a point-in-time restore and verifies that it recovered every record.
- **Cost monitoring** uses a monthly budget with alerts when actual spend reaches 80% of the budget or forecast spend reaches 100%.
- **Account hardening** enables S3 account-level public access block, EBS encryption by default, and a 14-character password policy when you set `-var harden=true`. AWS Config records the baseline state before hardening.

## Architecture

- **Network.** A VPC contains two private subnets and has no internet gateway or NAT. The workload reaches Systems Manager through interface endpoints and package repositories through an S3 gateway endpoint. Terraform removes all rules from the default security group, and VPC flow logs go to an encrypted log group.
- **Compute.** One Amazon Linux 2023 instance runs without a public IP or an SSH key. It requires IMDSv2 and uses an encrypted root volume. Administrators connect through Session Manager.
- **Organizations.** Terraform defines a Workloads OU with service control policies (SCPs) in `policies/` to protect audit and detection services, prevent member accounts from leaving the organization, restrict regions, and deny actions by root users in member accounts. The management account is exempt from SCPs. The SCPs remain untested because this setup has no member account.

## Design Decisions

- Hardening is opt-in so the detective controls can measure the effect of the account-level changes.
- The baseline places interface endpoints in one subnet to reduce cost. A production deployment places them in every Availability Zone that runs workloads.
- Logs, SNS, and AWS Config delivery share a KMS key. The key policy limits each service to its required permissions. Backups and table data use a separate key.
- Logs are retained for 365 days, and the CloudTrail bucket transitions logs to Glacier Instant Retrieval after 90 days.

## Getting Started

### Deploy and Verify

The baseline costs about $1 to $2 per day while deployed, primarily for interface endpoints, KMS, and AWS Config.

```sh
scripts/up.sh            # init and apply (costs money while deployed)
scripts/up.sh harden     # apply the account-level fixes
scripts/compliance_snapshot.sh before|after
scripts/ssm_check.sh     # Session Manager and patch compliance
scripts/restore_test.sh  # timed point-in-time restore
scripts/down.sh          # destroy everything
```

## Results

The Terraform configuration was written, validated, scanned, and planned against a live AWS account. `terraform plan` reported 105 resources.

### Static Analysis

Checkov 3.4.14 results are recorded in `results/checkov-before.txt` and `results/checkov-after.txt`.

| | Passed | Failed | Skipped |
|---|---|---|---|
| First scan | 198 | 23 | 0 |
| After fixes | 210 | 0 | 12 |

The 11 fixes covered 1-year log retention (2 findings), SNS encryption, KMS encryption, versioning, and lifecycle configuration for the AWS Config bucket, aborting incomplete uploads, a customer-managed key for DynamoDB, an explicit backup key policy, EBS optimization, and detailed monitoring.

The code documents the rationale for 12 accepted findings. These cover access logging and cross-region replication for the log buckets, S3 event notifications, the CloudTrail SNS topic (alarms publish to SNS), GuardDuty organization delegation in a single account, Availability Zone pinning, and standard `Resource "*"` account-root statements in KMS key policies.

## Roadmap

- Apply the baseline and record AWS Config compliance before and after hardening, restore time, and patch compliance.
- Enforce SCPs across member accounts through AWS Control Tower.
- Add cross-region DR, an Elastic Load Balancer, RDS, and centralized logging across accounts.
