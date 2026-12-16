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

# Tests the _SERVICE rule of build-push-deploy-workshop-service.yaml, read from the file itself,
# and that the chart refuses to render without a name. Run from anywhere; needs helm.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$HERE/../../../cloudbuild/build-push-deploy-workshop-service.yaml"
RULE="$(grep -o '\^\[a-z0-9\].*-service\$\$' "$BUILD" | head -1 | sed 's/\$\$$/$/')"
pass=0; failed=0
ok()  { pass=$((pass+1)); echo "ok   $1"; }
bad() { failed=$((failed+1)); echo "FAIL $1"; }
[ -n "$RULE" ] && ok "the rule is read from the build file" || bad "the rule is read from the build file"
for n in pkg16mesh02-service student07-service a-service; do
  [[ "$n" =~ $RULE ]] && ok "accepted: $n" || bad "accepted: $n"
done
long="$(printf 'a%.0s' {1..50})-service"
for n in door-control PKG16-service 'x;rm -rf /-service' ../evil-service -service 'pkg16 mesh-service' "$long" ''; do
  [[ "$n" =~ $RULE ]] && bad "rejected: '$n'" || ok "rejected: '$n'"
done
helm template t "$HERE/.." >/dev/null 2>&1 && bad "the chart refuses to render without a name" || ok "the chart refuses to render without a name"
helm template t "$HERE/.." --set name=a-service,image.repository=r | grep -q 'image: "r/a-service:' \
  && ok "the image is named after the service" || bad "the image is named after the service"
echo "$pass passed, $failed failed"; [ "$failed" -eq 0 ]
