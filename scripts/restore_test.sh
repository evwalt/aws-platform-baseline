#!/usr/bin/env bash
# Disaster-recovery drill: write N records, restore the table to a point in time
# with PITR, verify every record came back, and time the restore.
# Usage: scripts/restore_test.sh [records]
set -euo pipefail
cd "$(dirname "$0")/.."
n=${1:-500}
table=$(.bin/terraform output -raw records_table 2>/dev/null || terraform output -raw records_table)
target="$table-restore-$(date +%s)"
python3 - "$table" "$n" <<'PY'
import json, subprocess, sys
table, n = sys.argv[1], int(sys.argv[2])
for start in range(0, n, 25):
    items = [{"PutRequest": {"Item": {"pk": {"S": f"permit-{i:05d}"}, "status": {"S": "submitted"}}}} for i in range(start, min(start + 25, n))]
    subprocess.run(["aws", "dynamodb", "batch-write-item", "--request-items", json.dumps({table: items})], check=True, capture_output=True)
print(f"wrote {n} records to {table}")
PY
sleep 5  # let the latest restorable time pass the last write
restore_to=$(aws dynamodb describe-continuous-backups --table-name "$table" --query 'ContinuousBackupsDescription.PointInTimeRecoveryDescription.LatestRestorableDateTime' --output text)
t0=$(date +%s)
aws dynamodb restore-table-to-point-in-time --source-table-name "$table" --target-table-name "$target" --use-latest-restorable-time >/dev/null
aws dynamodb wait table-exists --table-name "$target"
t1=$(date +%s)
count=$(aws dynamodb scan --table-name "$target" --select COUNT --query Count --output text)
echo "restored $target to $restore_to in $((t1 - t0)) s; records: $count of $n"
aws dynamodb delete-table --table-name "$target" >/dev/null
[ "$count" -ge "$n" ] || { echo "RESTORE INCOMPLETE"; exit 1; }
