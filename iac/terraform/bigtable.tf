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

resource "google_bigtable_instance" "production_instance" {
  name = "bigtable-production-storage"
  # Deletion protection disabled for sandbox/dev environment to enable clean terraform destroy
  # This allows automated teardown without manual intervention and was added to fix race conditions
  # during platform teardown. WARNING: For production environments, set to true to prevent data loss.
  deletion_protection = false

  cluster {
    cluster_id   = "bigtable-production-cluster"
    zone         = var.zone
    num_nodes    = 1
    storage_type = "HDD"
  }

  # Without this the instance can be created in the same apply that enables
  # bigtableadmin, and on a project where the API was off the create loses the
  # race. Every other resource here already declares the dependency.
  depends_on = [google_project_service.project_apis]
}

resource "google_bigtable_table" "table" {
  name          = "telemetry"
  instance_name = google_bigtable_instance.production_instance.name
  # Deletion protection disabled for sandbox/dev environment to enable clean terraform destroy
  # This allows automated teardown without manual intervention and was added to fix race conditions
  # during platform teardown. WARNING: For production environments, set to "PROTECTED" to prevent data loss.
  deletion_protection = "UNPROTECTED"

  column_family {
    family = "static"
  }

  column_family {
    family = "dynamic"
  }
}

output "bigtable_instance_name" {
  value = google_bigtable_instance.production_instance.name
}

output "bigtable_table_name" {
  value = google_bigtable_table.table.name
}
