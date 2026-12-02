#!/usr/bin/env bash
# Record AWS Config rule compliance and Security Hub control status to results/.
# Usage: scripts/compliance_snapshot.sh <label>
set -euo pipefail
cd "$(dirname "$0")/.."
label=${1:?label}
out=results/compliance-$label.json
aws configservice start-config-rules-evaluation --config-rule-names $(aws configservice describe-config-rules --query 'ConfigRules[].ConfigRuleName' --output text | tr '\t' ' ' | cut -d' ' -f1-25) >/dev/null 2>&1 || true
aws configservice describe-compliance-by-config-rule --output json > "$out"
python3 - "$out" <<'PY'
import json, sys, collections
rules = json.load(open(sys.argv[1]))["ComplianceByConfigRules"]
c = collections.Counter(r["Compliance"]["ComplianceType"] for r in rules)
print(f"Config rules: {len(rules)} total, {c.get('COMPLIANT',0)} compliant, {c.get('NON_COMPLIANT',0)} non-compliant, {c.get('INSUFFICIENT_DATA',0)} insufficient data")
for r in sorted(rules, key=lambda r: r["ConfigRuleName"]):
    if r["Compliance"]["ComplianceType"] != "COMPLIANT":
        print(f"  {r['Compliance']['ComplianceType']:<17} {r['ConfigRuleName']}")
PY
aws securityhub get-findings --filters '{"RecordState":[{"Value":"ACTIVE","Comparison":"EQUALS"}],"WorkflowStatus":[{"Value":"NEW","Comparison":"EQUALS"}],"ComplianceStatus":[{"Value":"FAILED","Comparison":"EQUALS"}]}' \
  --query 'Findings[].[Severity.Label,Compliance.SecurityControlId,Title]' --output text 2>/dev/null | sort | uniq > "results/securityhub-failed-$label.txt" || true
echo "Security Hub failed controls: $(wc -l < results/securityhub-failed-$label.txt | tr -d ' ') (results/securityhub-failed-$label.txt)"
