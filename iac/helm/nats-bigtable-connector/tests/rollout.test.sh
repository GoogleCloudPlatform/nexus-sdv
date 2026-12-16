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

# A changed pipeline or a changed message definition must restart the connector: it reads
# both once, at start. The pod template therefore carries a checksum of each, and this test
# checks that the checksum follows the content. It also checks that the chart refuses to render
# without the message definitions, which the pipelines copy from proto/ into files/. Needs helm.
#   ./rollout.test.sh
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHART="$HERE/.."
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  ok   $1"; }
bad() { fail=$((fail+1)); echo "  FAIL $1"; }
PROTO="$HERE/../../../../proto"
sum_of() { helm template t "$1" --show-only templates/deployment.yaml 2>/dev/null | sed -n "s/^ *checksum\/$2: *//p" | head -n 1; }

cp -RL "$CHART" "$WORK/bare"
helm template t "$WORK/bare" >/dev/null 2>&1 \
  && bad "the chart refuses to render without the message definitions" || ok "the chart refuses to render without the message definitions"

cp -RL "$CHART" "$WORK/chart"; mkdir -p "$WORK/chart/files"
cp "$PROTO/telemetry.proto" "$PROTO/metrics_report.proto" "$PROTO/vehicle_telemetry.proto" "$WORK/chart/files/"
# apiVersion must start its own line: a template action that trims a line break can join it
# to the license header's last comment line, and Kubernetes then rejects the document.
joined="$(helm template t "$WORK/chart" 2>/dev/null | grep -cE '^#.+apiVersion:')"
[ "$joined" = 0 ] && ok "no apiVersion is joined to a comment line" || bad "no apiVersion is joined to a comment line ($joined found)"

before_config="$(sum_of "$WORK/chart" config)"; before_proto="$(sum_of "$WORK/chart" proto)"
[ -n "$before_config" ] && ok "the pod template carries a checksum of the pipeline" || bad "the pod template carries a checksum of the pipeline"
[ -n "$before_proto" ]  && ok "the pod template carries a checksum of the message definitions" || bad "the pod template carries a checksum of the message definitions"

printf '\n# changed\n' >> "$WORK/chart/templates/configmap-template.yaml"
[ -n "$before_config" ] && [ "$(sum_of "$WORK/chart" config)" != "$before_config" ] \
  && ok "a changed pipeline changes its checksum" || bad "a changed pipeline changes its checksum"
printf '\n// changed\n' >> "$WORK/chart/files/telemetry.proto"
[ -n "$before_proto" ] && [ "$(sum_of "$WORK/chart" proto)" != "$before_proto" ] \
  && ok "a changed message definition changes its checksum" || bad "a changed message definition changes its checksum"
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
