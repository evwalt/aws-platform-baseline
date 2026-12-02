#!/usr/bin/env bash
# Deploy the baseline. Pass "harden" to also apply the account-level fixes.
set -euo pipefail
cd "$(dirname "$0")/.."
TF=${TF:-terraform}; command -v "$TF" >/dev/null || TF=.bin/terraform
"$TF" init -input=false
if [ "${1:-}" = "harden" ]; then "$TF" apply -input=false -var harden=true; else "$TF" apply -input=false; fi
