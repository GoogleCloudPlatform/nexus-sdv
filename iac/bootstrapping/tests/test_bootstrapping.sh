#!/bin/bash
# Copyright (c) 2026 Valtech Mobility, All Rights Reserved.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#         http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

set -euo pipefail

# Define the directory containing the scripts
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "Running bootstrapping tests in $SCRIPT_DIR..."

# 1. Check for existence of key scripts
REQUIRED_FILES=(
  "bootstrap-platform.sh"
  "teardown-platform.sh"
  "bucket-lifecycle-rules.json"
)

for file in "${REQUIRED_FILES[@]}"; do
  if [ ! -f "$SCRIPT_DIR/$file" ]; then
    echo "❌ Error: Required file '$file' not found."
    exit 1
  else
    echo "✅ Found '$file'."
  fi
done

# 2. Check syntax of shell scripts
echo "Checking syntax of shell scripts..."
find "$SCRIPT_DIR" -maxdepth 1 -name "*.sh" | while read -r script; do
  if bash -n "$script"; then
    echo "✅ Syntax OK: $(basename "$script")"
  else
    echo "❌ Syntax Error: $(basename "$script")"
    exit 1
  fi
done

echo "All bootstrapping tests passed!"
