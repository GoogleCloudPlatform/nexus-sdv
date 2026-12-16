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

"""The subject names the format and the vehicle.

Run:  python3 -m unittest discover -s tests   (no dependencies needed)
"""
import unittest

from nexus_sdk.subjects import telemetry_subject


class TelemetrySubject(unittest.TestCase):
    def test_family_then_vin(self):
        self.assertEqual(telemetry_subject("VIN1"), "telemetry.VIN1")

    def test_a_vin_that_would_change_the_subject_is_refused(self):
        for vin in ["", "A.B", "A B", "A*", "A>"]:
            with self.assertRaises(ValueError, msg=repr(vin)):
                telemetry_subject(vin)


if __name__ == "__main__":
    unittest.main()
