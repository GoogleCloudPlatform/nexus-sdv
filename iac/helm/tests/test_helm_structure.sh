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

# Define the directory containing the charts
HELM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "Running Helm structure tests in $HELM_DIR..."

# List of expected chart directories
CHARTS=(
  "keycloak"
  "nats"
  "nats-auth-callout"
  "nats-bigtable-connector"
  "registration"
)

for chart in "${CHARTS[@]}"; do
  CHART_PATH="$HELM_DIR/$chart"
  
  if [ ! -d "$CHART_PATH" ]; then
    echo "❌ Error: Chart directory '$chart' not found."
    exit 1
  fi

  # Check for Chart.yaml
  if [ ! -f "$CHART_PATH/Chart.yaml" ]; then
    echo "❌ Error: '$chart/Chart.yaml' missing."
    exit 1
  else
    echo "✅ Found '$chart/Chart.yaml'."
  fi

  # Check for values.yaml
  if [ ! -f "$CHART_PATH/values.yaml" ]; then
    echo "❌ Error: '$chart/values.yaml' missing."
    exit 1
  else
    echo "✅ Found '$chart/values.yaml'."
  fi
done

echo "All Helm structure tests passed!"
