#!/usr/bin/env bash
# One-time setup: point git at the tracked hooks directory.
# Run this once per clone.
set -euo pipefail
git config core.hooksPath .githooks
echo "hooksPath set to .githooks"
