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

variable "environment" {
  type        = string
  description = "The environment where the infrastructure will be deployed"
}

variable "region" {
  type        = string
  description = "The region in which to deploy the resources"
}

variable "zone" {
  type        = string
  description = "The zone in which to deploy the resources"
}

variable "project_id" {
  type        = string
  description = "The project id of your project in GCP"
}

variable "enable_github_oidc" {
  type        = bool
  description = "Enable creation of Workload Identity Federation for GitHub Actions. Set to false for Cloud Build / Cloud Shell setups."
  default     = true
}

variable "repository" {
  type        = string
  description = "The URL of your (forked) repository"
}

variable "deployment_suffix" {
  type        = string
  description = "Unique suffix per deployment instance; prevents name collisions with WIF pools and CA pools still in GCP recovery periods after teardown"
}

variable "github_org" {
  type        = string
  description = "The ID of your Github organization"
}

variable "pki_strategy" {
  description = "Strategy: 'local' or 'remote'"
  type        = string
  default     = "local"
}

variable "keycloak_hostname" {
  type        = string
  description = "The hostname for Keycloak service"
}

variable "nats_hostname" {
  type        = string
  description = "The hostname for NATS service"
}

variable "registration_hostname" {
  type        = string
  description = "The hostname for the registration server"
}

variable "base_domain" {
  type        = string
  description = "The base domain to append to hostnames"
}

variable "existing_dns_zone" {
  type        = string
  default     = ""
  description = "Name of existing Cloud DNS zone to use (leave empty to create new)"
}

variable "existing_server_ca" {
  type        = string
  default     = ""
  description = "Name of existing server CA to use (leave empty to create new)"
}

variable "existing_server_ca_pool" {
  type        = string
  default     = ""
  description = "Pool name of existing server CA (required if existing_server_ca is set)"
}

variable "existing_factory_ca" {
  type        = string
  default     = ""
  description = "Name of existing factory CA to use (leave empty to create new)"
}

variable "existing_factory_ca_pool" {
  type        = string
  default     = ""
  description = "Pool name of existing factory CA (required if existing_factory_ca is set)"
}

variable "existing_reg_ca" {
  type        = string
  default     = ""
  description = "Name of existing registration CA to use (leave empty to create new)"
}

variable "existing_reg_ca_pool" {
  type        = string
  default     = ""
  description = "Pool name of existing registration CA (required if existing_reg_ca is set)"
}

variable "wif_pool_id" {
  type        = string
  default     = ""
  description = "ID of Workload Identity Pool to be created for github"
}

variable "wif_provider_id" {
  type        = string
  default     = "github"
  description = "ID of Workload Identity Provider to be created for github"
}

variable "created_reg_ca_pool" {
  type        = string
  default     = ""
  description = "Pool name of fresh created registration CA (required if existing_reg_ca is NOT set)"
}

variable "created_server_ca_pool" {
  type        = string
  default     = ""
  description = "Pool name of fresh created server CA (required if existing_reg_ca is NOT set)"
}

variable "created_factory_ca_pool" {
  type        = string
  default     = ""
  description = "Pool name of fresh created factory CA (required if existing_reg_ca is NOT set)"
}

# Full resource path of the 2nd-gen Cloud Build repository, e.g.
# projects/<p>/locations/<r>/connections/<conn>/repositories/<repo>.
# Discovered and written into .bootstrap_env by
# iac/bootstrapping/tools/setup-cloudbuild-triggers.sh — the connection name is
# operator-chosen and cannot be derived, so it is found once there rather than
# rediscovered by Terraform on every plan.
variable "cloudbuild_repo_resource" {
  description = "Cloud Build 2nd-gen repository resource path (from setup-cloudbuild-triggers.sh)"
  type        = string
  default     = ""
}
