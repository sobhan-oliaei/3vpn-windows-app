#!/usr/bin/env bash
# Binary assets (icons, fonts, images) are stored as base64 text
# (<name>.b64) in this repository. Run once after cloning:
#   bash scripts/decode-assets.sh
set -euo pipefail
cd "$(dirname "$0")/.."
find . -name '*.b64' -type f | while read -r f; do
  base64 -d "$f" > "${f%.b64}"
  echo "decoded ${f%.b64}"
done
