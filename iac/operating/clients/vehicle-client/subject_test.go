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

import (
	"testing"
)

// The subject names the format and the vehicle: the Nexus message goes on
// telemetry.<vin>, Google's SDV report on telemetry-aaos-sdv.<vin>.
func TestTelemetrySubjectIsFamilyThenVin(t *testing.T) {
	v := &VehicleClient{VIN: "VIN1"}
	if got := v.buildTelemetrySubject(); got != "telemetry.VIN1" {
		t.Errorf("TelemetryMessage subject = %q, want telemetry.VIN1", got)
	}
}

func TestMetricsReportSubjectIsTheAaosSdvFamily(t *testing.T) {
	v := &VehicleClient{VIN: "VIN1"}
	if got := v.buildMetricsReportSubject(); got != "telemetry-aaos-sdv.VIN1" {
		t.Errorf("MetricsReport subject = %q, want telemetry-aaos-sdv.VIN1", got)
	}
}

// Until 2026-10-09 TELEMETRY_PREFIX moved the Nexus message into the family that carries
// Google's report. The variable no longer has an effect.
func TestTelemetryPrefixNoLongerChangesTheFamily(t *testing.T) {
	t.Setenv("TELEMETRY_PREFIX", "prod.bigtable")
	v := &VehicleClient{VIN: "VIN1"}
	if got := v.buildTelemetrySubject(); got != "telemetry.VIN1" {
		t.Errorf("with TELEMETRY_PREFIX set the subject = %q, want telemetry.VIN1", got)
	}
}
