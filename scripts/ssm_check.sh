#!/usr/bin/env bash
# Confirm the private instance is managed by Systems Manager (no SSH, no public IP),
# run a patch scan now, and print its patch compliance.
set -euo pipefail
cd "$(dirname "$0")/.."
id=$(.bin/terraform output -raw instance_id 2>/dev/null || terraform output -raw instance_id)
aws ec2 describe-instances --instance-ids "$id" --query 'Reservations[0].Instances[0].[PublicIpAddress,MetadataOptions.HttpTokens,KeyName]' --output text | awk '{print "public IP: "$1"  IMDS tokens: "$2"  key pair: "$3}'
aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$id" --query 'InstanceInformationList[0].[PingStatus,PlatformName,PlatformVersion,AgentVersion]' --output text
cmd=$(aws ssm send-command --instance-ids "$id" --document-name AWS-RunPatchBaseline --parameters Operation=Scan --query Command.CommandId --output text)
aws ssm wait command-executed --command-id "$cmd" --instance-id "$id" || true
aws ssm describe-instance-patch-states --instance-ids "$id" --query 'InstancePatchStates[0].[InstalledCount,MissingCount,FailedCount,InstalledPendingRebootCount,OperationEndTime]' --output text | awk '{print "patches installed: "$1"  missing: "$2"  failed: "$3"  pending reboot: "$4"  scanned: "$5}'
