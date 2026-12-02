# aws-platform-baseline

Terraform for a single AWS account's security and operations baseline: audit logging, detective controls, a private workload network managed through Systems Manager, backups, and cost alerts. Organizations service control policies are defined for member accounts.

Status: written, validated, statically scanned, and planned against a live account (`terraform plan`: 105 resources). **Not deployed**: applying it costs about $1 to $2 a day, mainly for the interface endpoints, KMS, and AWS Config.

## What it sets up

- **Audit logging:** a multi-region CloudTrail trail with log file validation, written to a versioned, private S3 bucket encrypted with a customer managed KMS key (rotation on). Logs also stream to CloudWatch Logs.
- **Alarms:** CIS-style metric filters on root account use, unauthorized API calls, console logins without MFA, IAM policy changes, CloudTrail changes, and security group changes. Each alarm publishes to an encrypted SNS topic.
- **Detective controls:** an AWS Config recorder (all resource types) with 22 managed rules, GuardDuty, and Security Hub with the AWS Foundational Security Best Practices standard.
- **Network:** a VPC with two private subnets and no internet gateway or NAT. Systems Manager is reached through interface endpoints and package repositories through an S3 gateway endpoint. The default security group is emptied, and VPC flow logs go to an encrypted log group.
- **Compute:** one Amazon Linux 2023 instance with no public IP and no SSH key. IMDSv2 is required and the root volume is encrypted. It is administered through Session Manager.
- **Patching:** a daily Patch Manager scan association, plus a weekly maintenance window that installs patches and reboots if needed.
- **Backup and DR:** a DynamoDB table with point-in-time recovery and a customer managed key, plus an AWS Backup plan (daily, 35-day retention) into its own encrypted vault. `scripts/restore_test.sh` times a point-in-time restore and checks that every record came back.
- **Cost:** a monthly budget with 80% actual and 100% forecast alerts.
- **Account hardening:** S3 account-level public access block, EBS encryption by default, and a 14-character password policy, behind `-var harden=true`. Config records the "before" state first.
- **Organizations:** a Workloads OU with SCPs that protect the audit and detection services, deny leaving the organization, restrict regions, and deny the root user in member accounts (`policies/`). SCPs never restrict the management account. There is no member account here, so they are untested.

## Design decisions

- Hardening is a separate switch so that the detective controls can measure what it changes.
- Interface endpoints sit in one subnet to keep the lab cheap. A production build places them in every AZ that runs workloads.
- One KMS key covers logs, SNS, and Config delivery, with each service granted only what it needs. Backups and table data use a separate key.
- Log retention is 365 days, and the trail bucket archives to Glacier Instant Retrieval at 90 days.

## Static analysis

Checkov 3.4.14 (`results/checkov-before.txt`, `results/checkov-after.txt`):

| | Passed | Failed | Skipped |
|---|---|---|---|
| First scan | 198 | 23 | 0 |
| After fixes | 210 | 0 | 12 |

Fixed (11): 1-year log retention (2), SNS encryption, Config bucket KMS encryption, versioning, and lifecycle, aborting incomplete uploads, DynamoDB customer managed key, an explicit backup key policy, EBS optimization, and detailed monitoring.

Accepted, with the reason inline in the code (12): access logs and cross-region replication for the log buckets, S3 event notifications, the CloudTrail SNS topic (alarms publish instead), GuardDuty organization delegation in a single account, AZ pinning, and the standard `Resource "*"` account-root statements in KMS key policies.

## Run it

```sh
scripts/up.sh            # init and apply (costs money while deployed)
scripts/up.sh harden     # apply the account-level fixes
scripts/compliance_snapshot.sh before|after
scripts/ssm_check.sh     # Session Manager and patch compliance
scripts/restore_test.sh  # timed point-in-time restore
scripts/down.sh          # destroy everything
```

## Not built

- Control Tower and member accounts, so the SCPs are defined but not enforced on anything.
- Deployment and measured results: Config compliance before and after, the restore time, and patch compliance.
- Cross-region DR, an Elastic Load Balancer, RDS, and centralized logging across multiple accounts.
