// Copyright (c) 2026 Valtech Mobility, All Rights Reserved.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//         http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

package main

import "net/url"

// redactURL returns the URL without its userinfo. The chart hands the callout a NATS_URL
// with the password embedded, and the DEBUG start-up log used to print it verbatim — into
// Cloud Logging, on every start. A value that does not parse is not echoed either.
func redactURL(raw string) string {
	u, err := url.Parse(raw)
	if err != nil {
		return "(unparseable URL, not shown)"
	}
	u.User = nil
	return u.String()
}
