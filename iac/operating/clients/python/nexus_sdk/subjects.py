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

"""The NATS subjects this SDK publishes on.

The subject names the format and the vehicle: the Nexus message (TelemetryMessage) goes on
telemetry.<VIN>. A message carries readings of several sensors, so no sensor is named.
"""


def telemetry_subject(vin: str) -> str:
    """The subject for a vehicle's TelemetryMessage.

    The VIN becomes one token of the subject, so it must be one: a dot would add a token, a
    wildcard or a space would not be a subject at all.
    """
    if not vin or any(c in vin for c in ".*> \t\r\n"):
        raise ValueError(f"not usable as a subject token: {vin!r}")
    return f"telemetry.{vin}"
