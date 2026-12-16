#!/usr/bin/env bash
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

# Puts our Manager into Google's quickstart in an AOSP tree, so the image carries it.
# Keeps the original once as main.rs.google.
#   ./stage.sh <aosp-root>
set -euo pipefail
AOSP="${1:?usage: stage.sh <aosp-root>}"
Q="$AOSP/system/software_defined_vehicle/samples/quickstart"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -f "$Q/services/Manager/src/main.rs.google" ] || cp "$Q/services/Manager/src/main.rs" "$Q/services/Manager/src/main.rs.google"
cp "$HERE/Manager/src/main.rs" "$Q/services/Manager/src/main.rs"
echo "staged: $Q/services/Manager/src/main.rs"
