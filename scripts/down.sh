#!/usr/bin/env bash
# Remove everything this repo created. KMS keys enter a 7-day deletion window.
# The organization is deleted last; it must have no member accounts.
set -euo pipefail
cd "$(dirname "$0")/.."
TF=${TF:-terraform}; command -v "$TF" >/dev/null || TF=.bin/terraform
"$TF" destroy -input=false
