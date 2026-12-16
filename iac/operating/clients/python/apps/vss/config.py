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

# config.py

# Netzwerk-Einstellungen
KUKSA_IP = '127.0.0.1'
KUKSA_PORT = 56789  # Dein gemappter Docker-Port

# Vehicle metadata (Nexus static column family)
VIN = "WMI-NEXUS-789"
VEHICLE_MODEL = "Nexus-SDV-Prototype-V1"

# VSS paths (COVESA standard)
PATH_SPEED = 'Vehicle.Speed'
PATH_BATTERY = 'Vehicle.Powertrain.Battery.StateOfCharge'

# Thresholds used by the logic
SPEED_THRESHOLD_CRITICAL = 120.0