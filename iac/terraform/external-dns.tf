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

# External DNS IAM Configuration
#
# This file configures IAM permissions for External DNS using Workload Identity
# to automatically create and manage DNS records in Cloud DNS

# Grant DNS admin permissions directly to the Kubernetes service account
# using the new principal:// format recommended by Google
resource "google_project_iam_member" "external_dns_admin" {
  project    = var.project_id
  role       = "roles/dns.admin"
  member     = "principal://iam.googleapis.com/projects/${data.google_project.project.number}/locations/global/workloadIdentityPools/${var.project_id}.svc.id.goog/subject/ns/external-dns/sa/external-dns"
  depends_on = [google_container_cluster.gke_cluster]
}

# Output for reference
output "external_dns_workload_identity_member" {
  description = "Workload Identity member for External DNS"
  value       = "principal://iam.googleapis.com/projects/${data.google_project.project.number}/locations/global/workloadIdentityPools/${var.project_id}.svc.id.goog/subject/ns/external-dns/sa/external-dns"
}
