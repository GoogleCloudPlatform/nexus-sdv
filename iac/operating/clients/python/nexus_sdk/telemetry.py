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

from uuid import uuid4
from proto import telemetry_pb2
from datetime import datetime, timezone
from dataclasses import dataclass
from proto.telemetry_pb2 import DataType

@dataclass
class SensorReading:
    sensor: str
    value: str
    data_type: telemetry_pb2.DataType
def telemetry_message(vin: str, readings: list[SensorReading]) -> telemetry_pb2.TelemetryMessage:
    timestamp=datetime.now(timezone.utc)

    return telemetry_pb2.TelemetryMessage(
        message_id=str(uuid4()),
        schema_version=1,
        device_id=vin,

        sensor_data=[
            telemetry_pb2.SensorReading(
                timestamp=timestamp,
                sensor=reading.sensor,
                value=reading.value,
                data_type=reading.data_type,
            )
            for reading in readings
        ]
    )