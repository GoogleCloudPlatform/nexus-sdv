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

locals {
  use_existing_dns_zone = var.pki_strategy == "remote" && var.existing_dns_zone != ""
  create_dns_zone       = var.pki_strategy == "remote" && var.existing_dns_zone == ""
}

# Create new DNS zone only if not using existing
resource "google_dns_managed_zone" "sdv_zone" {
  count       = local.create_dns_zone ? 1 : 0

  name        = replace(var.base_domain, ".", "-")
  dns_name    = "${var.base_domain}."
  description = "Managed by Terraform for Nexus SDV"
  visibility  = "public"
  project     = var.project_id

  depends_on = [google_project_service.remote_apis]
}

# Reference existing DNS zone if provided
data "google_dns_managed_zone" "existing_zone" {
  count   = local.use_existing_dns_zone ? 1 : 0
  name    = var.existing_dns_zone
  project = var.project_id
}

# Output nameservers from whichever zone we're using
output "name_servers" {
  description = "Nameservers to configure at your registrar"
  value = local.use_existing_dns_zone ? try(data.google_dns_managed_zone.existing_zone[0].name_servers, []) : (
    local.create_dns_zone ? try(google_dns_managed_zone.sdv_zone[0].name_servers, []) : []
  )
}