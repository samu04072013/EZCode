#!/usr/bin/env bash
# Run the EZCode headless test suite.
set -euo pipefail
cd "$(dirname "$0")/.."
exec godot --headless --path . -s tests/test_runner.gd "$@"
