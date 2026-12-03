#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/build.sh
dist/SliceBox.app/Contents/MacOS/SliceBox --self-test
python3 scripts/verify_editing_meshes.py dist/test-results/editing-topology --output dist/test-results/editing-independent-audit.json
