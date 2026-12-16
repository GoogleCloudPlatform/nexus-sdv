# Operations

This guide covers a Nexus SDV platform from installation to teardown. It explains how to verify a deployment with the platform health check, keep it running with the scripts in [`iac/operating/`](../iac/operating/), prove the data path with test vehicles, and remove an environment without leaving resources behind.

## Contents

- [Prerequisites](#prerequisites)
- [Installation and Verification](#installation-and-verification)
- [Platform Inventory](#platform-inventory)
  - [Components and images](#components-and-images)
  - [NATS accounts and identities](#nats-accounts-and-identities)
  - [GCP service accounts](#gcp-service-accounts)
  - [Databases](#databases)
  - [Secrets](#secrets)
- [Platform Health Check](#platform-health-check)
  - [Running the health check](#running-the-health-check)
  - [Interpreting the results](#interpreting-the-results)
  - [Scheduling and monitoring](#scheduling-and-monitoring)
- [Operational Tooling](#operational-tooling)
  - [Maintenance schedule](#maintenance-schedule)
  - [Preflight validation](#preflight-validation)
  - [Environment inventory](#environment-inventory)
  - [Certificate management](#certificate-management)
  - [Component updates](#component-updates)
  - [Identity and access management](#identity-and-access-management)
  - [NATS inspection with nats-box](#nats-inspection-with-nats-box)
  - [Logs](#logs)
  - [Resource protection policy](#resource-protection-policy)
- [Test Clients and Simulators](#test-clients-and-simulators)
  - [End-to-end verification in Cloud Build](#end-to-end-verification-in-cloud-build)
  - [Go client](#go-client)
  - [Python client and simulators](#python-client-and-simulators)
  - [Data verification](#data-verification)
- [Decommissioning](#decommissioning)
  - [Post-teardown verification](#post-teardown-verification)
  - [Forced resource cleanup](#forced-resource-cleanup)
- [Troubleshooting](#troubleshooting)
- [Integration Testing](#integration-testing)
- [Tooling Reference](#tooling-reference)

## Prerequisites

| Tool | Required for |
|---|---|
| `gcloud`, signed in to the project | all tools and pipelines |
| `kubectl` | local health-check runs, port-forwards, log inspection |
| `curl`, `openssl`, `jq` | health check, certificate status, Keycloak scripts, factory launcher |
| `go` and `protoc` | Go client |
| `uv` | Python client and simulators |

Commands are written with `<REPO_ROOT>` for the path to your clone of this repository, so they work from any directory.

Each environment is described by one `.bootstrap_env` file: locally at `iac/bootstrapping/.bootstrap_env` (created by the bootstrap, gitignored), and in Cloud Storage at `gs://<PROJECT_ID>-bootstrap-envs/<name>.bootstrap_env`. The tools read the project, region, architecture and PKI strategy (`local` or `remote`) from it.

Commands in this guide carry one or more of the following classifications:

| Classification | Meaning |
|---|---|
| `Read-only` | Lists, describes or tests permissions. Safe to run against any environment. |
| `State-changing` | Creates or updates resources. Idempotent, but visible to every user of the environment. |
| `Billable build` | Runs in Cloud Build in the target project. Takes several minutes and incurs cost. |
| `Irreversible` | Deletes resources, or creates records that cannot be removed. |
| `Configuration` | Declares data for other tools. Changes nothing. |

## Installation and Verification

Installation is covered in [Platform Deployment](site/src/content/docs/getting-started/deployment.mdx). The `nexus-install` agent skill ([`.agents/plugins/nexus-sdv/skills/nexus-install/`](../.agents/plugins/nexus-sdv/skills/nexus-install/)) runs the same procedure from a coding agent.

A Cloud Build bootstrap ([`iac/cloudbuild/bootstrap-platform.yaml`](../iac/cloudbuild/bootstrap-platform.yaml)) ends by submitting the platform health check as a separate build, with the end-to-end data check switched on. The PASS/WARN/FAIL summary of that build is the verdict on the installation. The bootstrap log only links to it.

## Platform Inventory

What a bootstrap deploys, in the state of release 1.2.2. [`deploy-all.yaml`](../iac/cloudbuild/deploy-all.yaml) runs the deploy pipelines in order.

### Components and images

| Component | Namespace | Image or Helm chart | Pinned in |
|---|---|---|---|
| Keycloak | `base-services` | `quay.io/keycloak/keycloak:26.4.2` | [`keycloak/Chart.yaml`](../iac/helm/keycloak/Chart.yaml) (`appVersion`) |
| NATS hub and nats-box | `base-services` | Helm chart `nats/nats` 2.14.6, with `nats:2.14.6-alpine`, `natsio/nats-box:0.19.7` and `natsio/nats-server-config-reloader:0.23.0` (image tags not set in this repository) | [`nats.yaml.gotmpl`](../iac/helm/helmfile.d/nats.yaml.gotmpl) (chart version) |
| NATS-Bigtable connector | `base-services` | `ghcr.io/wombatwisdom/wombat:1.0.7` | [`nats-bigtable-connector/values.yaml`](../iac/helm/nats-bigtable-connector/values.yaml) |
| External Secrets Operator | `external-secrets-system` | Helm chart `external-secrets` 0.9.9, with `ghcr.io/external-secrets/external-secrets:v0.9.9` (image tag not set in this repository) | [`external-secrets.yaml.gotmpl`](../iac/helm/helmfile.d/external-secrets.yaml.gotmpl) (chart version) |
| external-dns, remote PKI only | `external-dns` | `registry.k8s.io/external-dns/external-dns:v0.15.0` | [`external-dns/deployment.yaml`](../iac/helm/external-dns/deployment.yaml) |
| Cloud SQL Auth Proxy, beside Keycloak and FleetView | as its service | `gcr.io/cloud-sql-connectors/cloud-sql-proxy:2.18.0` | [`keycloak/templates/deployment.yaml`](../iac/helm/keycloak/templates/deployment.yaml), [`data-web-client/templates/deployment.yaml`](../iac/helm/data-web-client/templates/deployment.yaml) |
| Init containers | as their service | `eclipse-temurin:21-jre-alpine` (Keycloak truststore), `busybox:1.28` (connector) | the same deployment templates |

The cluster pulls these images directly from their public registries. Only the base images of the Nexus builds go through the Docker Hub proxy `docker-hub` in Artifact Registry ([`registry.tf`](../iac/terraform/registry.tf)).

Cloud Build builds the Nexus services from this repository and pushes them to Artifact Registry. The image tag is `latest` unless the pipeline sets another one.

| Service | Namespace | Pipeline |
|---|---|---|
| auth-callout | `base-services` | [`build-push-nats-auth-callout.yaml`](../iac/cloudbuild/build-push-nats-auth-callout.yaml), [`deploy-nats-auth-callout.yaml`](../iac/cloudbuild/deploy-nats-auth-callout.yaml) |
| Registration server | `base-services` | [`build-push-deploy-registration.yaml`](../iac/cloudbuild/build-push-deploy-registration.yaml) |
| VIN registry | `base-services` | [`build-push-deploy-vin-registry.yaml`](../iac/cloudbuild/build-push-deploy-vin-registry.yaml) |
| Factory helper, remote PKI only | `factory` | [`build-push-deploy-factory-helper.yaml`](../iac/cloudbuild/build-push-deploy-factory-helper.yaml) |
| FleetView | `sample-services` | [`build-push-deploy-data-web-client.yaml`](../iac/cloudbuild/build-push-deploy-data-web-client.yaml) |

The builds use the following images:

| Use | Image | Pinned in |
|---|---|---|
| Cloud Build steps | `gcr.io/google.com/cloudsdktool/cloud-sdk:575.0.0`, `gcr.io/cloud-builders/gcloud` (by digest) | [`iac/cloudbuild/`](../iac/cloudbuild/) |
| Cloud Build steps | `ghcr.io/helmfile/helmfile:latest`, `gcr.io/cloud-builders/docker`, `gcr.io/cloud-builders/kubectl` | not pinned |
| Base images of the Nexus services, through `docker-hub` | `golang:1.25-alpine`, `rust:bookworm`, `node:22-alpine` | the `Dockerfile` of each service |
| Runtime base image of auth-callout and VIN registry | `alpine:latest` | not pinned. The Rust services run on `scratch` |

Pinning the four images marked "not pinned" is planned. Until then, each build can use a different version of them.

### NATS accounts and identities

The NATS deployment uses three named accounts and the global account ([`nats.yaml.gotmpl`](../iac/helm/helmfile.d/nats.yaml.gotmpl)). `auth-callout-service`, `connector` and the basic user authenticate with a password and bypass auth-callout. All other connections go through auth-callout.

| Account | Purpose |
|---|---|
| Global account | Vehicles and the NATS-Bigtable connector. auth-callout issues the vehicle users for this account. |
| `AUTH` | The auth-callout service, which validates external tokens and answers NATS authorization requests. |
| `APP` | The basic static user kept for compatibility with older tooling. |
| `SYS` | The NATS system account for server operations. |

| Identity | Account | Purpose |
|---|---|---|
| `auth-callout-service` | `AUTH` | Subscribes to NATS authorization requests and validates connection tokens |
| `connector` | Global | Streams telemetry subjects into Bigtable |
| Basic user | `APP` | Compatibility access for older tooling |
| Vehicle connection | Global | Short-lived NATS user JWT issued by auth-callout |

### GCP service accounts

Terraform provisions one service account per workload plus the cluster and CI identities.

| Service account | Used by |
|---|---|
| `keycloak-gsa` | Keycloak (Cloud SQL) |
| `bigtable-connector` | NATS-Bigtable connector (Bigtable writes) |
| `external-secrets-gsa` | External Secrets Operator (Secret Manager) |
| `registration-gsa` | Registration server |
| `fleet-ui-gsa` | FleetView (Bigtable reads, Cloud SQL) |
| `vin-registry-gsa` | VIN registry (Cloud SQL) |
| `factory-helper-gsa` | Factory helper (CA Service certificate requests) |
| `<env>-gke-nodes` | GKE node pool identity |
| `<env>-sa-github-oidc` | GitHub Actions through Workload Identity Federation. Created only with `enable_github_oidc` |

Bindings are declared in [`iac/terraform/iam.tf`](../iac/terraform/iam.tf), the node pool in [`gke.tf`](../iac/terraform/gke.tf), and the OIDC identity in [`workload-federation.tf`](../iac/terraform/workload-federation.tf).

### Databases

Cloud SQL hosts two relational databases ([`sql.tf`](../iac/terraform/sql.tf)). Bigtable is a separate NoSQL store.

| Database | Used by | Schema owner |
|---|---|---|
| `keycloak` | Keycloak | Managed by Keycloak |
| `nexus_acl` | VIN registry + FleetView | `vehicle_groups`, created by the FleetView deployment ([`build-push-deploy-data-web-client.yaml`](../iac/cloudbuild/build-push-deploy-data-web-client.yaml)), and `vin_events`, created by the VIN registry ([`main.go`](../cloud/vin-registry/main.go)) |

### Secrets

The bootstrap, the deploy pipelines and Terraform keep the configuration and the credentials of a platform in Secret Manager in its project. Cloud Build steps read them through `availableSecrets`. The External Secrets Operator copies the secrets of FleetView and of the NATS-Bigtable connector into Kubernetes Secrets ([`data-web-client/templates/externalsecret.yaml`](../iac/helm/data-web-client/templates/externalsecret.yaml), [`nats-bigtable-connector/templates/externalsecret.yaml`](../iac/helm/nats-bigtable-connector/templates/externalsecret.yaml)).

| Group | Secrets | Created by |
|---|---|---|
| CA private keys | `REGISTRATION_CA_KEY`. Local PKI only: `SERVER_CA_KEY`, `REGISTRATION_FACTORY_CA_KEY` | [`secrets.sh`](../iac/bootstrapping/lib/secrets.sh) |
| CA certificates and names | `REGISTRATION_CA_CERT`, `REGISTRATION_FACTORY_CA_CERT`. Local PKI: `SERVER_CA_CERT`. Remote PKI: `SERVER_CA_POOL`, `SERVER_CA`, `FACTORY_CA_POOL`, `FACTORY_CA` | `secrets.sh` |
| Server certificates and keys | `KEYCLOAK_TLS_*`, `REGISTRATION_SERVER_TLS_*`, `FLEETVIEW_TLS_*`, `FACTORY_HELPER_TLS_*`, `NATS_LEAF_TLS_*` | the deploy pipeline of each service in [`iac/cloudbuild/`](../iac/cloudbuild/) |
| NATS | `NATS_SERVER_USER` and `NATS_SERVER_PASSWORD` (basic user), `NATS_AUTH_CALLOUT_PASSWORD`, `NATS_CONNECTOR_PASSWORD`, `JWT_ACC_SIGNING_KEY` (the key auth-callout signs the user JWTs with), `NATS_AUTH_CALLOUT_NKEY_PUB` | `secrets.sh` |
| Keycloak | `KEYCLOAK_ADMIN_PASSWORD`, `KEYCLOAK_DB_PASSWORD`, `KEYCLOAK_JWK_B64`, `KEYCLOAK_ISSUER`, `KEYCLOAK_CLIENT_ID_WEB_CLIENT`, `KEYCLOAK_CLIENT_SECRET_WEB_CLIENT`, `FACTORY_OPERATOR_CLIENT_SECRET`, `NEXUS_FLEET_INITIAL_PASSWORD` | `secrets.sh`, [`deploy-keycloak.yaml`](../iac/cloudbuild/deploy-keycloak.yaml) |
| FleetView | `NEXTAUTH_SECRET`, `NEXTAUTH_URL`, `WEBCLIENT_DB_PASSWORD`, `NEXT_PUBLIC_GOOGLE_MAPS_API_KEY`, `NEXT_PUBLIC_GOOGLE_MAPS_MAP_ID` | `secrets.sh`, [`sql.tf`](../iac/terraform/sql.tf) |
| Settings | `GCP_PROJECT_ID`, `GCP_REGION`, `ENV`, `PKI_STRATEGY`, `DEPLOY_MODE`, `GKE_CLUSTER_NAME`, `IMAGE_REPO`, `BASE_DOMAIN`, the host names, the two certificate lifetimes, the e-mail addresses of the service accounts, `BIGTABLE_INSTANCE_ID`, `CLOUD_SQL_INSTANCE_CONNECTION_NAME` | `secrets.sh`, [`secrets.tf`](../iac/terraform/secrets.tf) |

**Important:** the private keys of the CAs are secrets in the project. Whoever can read them can sign certificates that the platform trusts. Refer to [Remote and Local PKI](ARCHITECTURE.md#remote-and-local-pki).

## Platform Health Check

[`iac/bootstrapping/tools/platform-health-check.sh`](../iac/bootstrapping/tools/platform-health-check.sh) validates a bootstrapped environment in the following sections:

| Section | Checks |
|---|---|
| APIs | the required Google Cloud APIs are enabled |
| Cloud Build | the bootstrap, teardown, test and health-check triggers exist |
| Infrastructure | GKE cluster status, Bigtable instance and table, Compute Engine service account |
| Nodes | `kubectl` reaches the cluster and every node is ready |
| Certificates | expiry of CA pools and certificates (remote PKI) or of the certificates in Secret Manager (local PKI) |
| Endpoints | DNS resolves and Keycloak, the NATS hub and the registration server answer |
| Base services | Deployments, StatefulSets and the NATS pod in `base-services` are available |
| Data pipeline (`--e2e` only) | both sample clients publish, and a new Bigtable row appears for each |

Every section except the last checks the deployment. Only the data pipeline section proves that telemetry reaches Bigtable.

### Running the health check

`Billable build`. Running the check in Cloud Build requires no local tooling, and its `kubectl` checks execute from within Google Cloud:

```bash
gcloud builds submit <REPO_ROOT> \
  --config=<REPO_ROOT>/iac/cloudbuild/platform-health-check.yaml \
  --project=<PROJECT_ID> --region=<REGION> \
  --substitutions=^::^_TARGET_MODE=file::_BOOTSTRAP_ENV_GCS_PATH=gs://<PROJECT_ID>-bootstrap-envs/<name>.bootstrap_env
```

| Substitution | Values | Default |
|---|---|---|
| `_TARGET_MODE` | `file` (one environment, `_BOOTSTRAP_ENV_GCS_PATH`), `dir` (all files in `_BOOTSTRAP_ENVS_DIR`), `project` (`_TARGET_PROJECT`, no environment file, so checks that need host names are skipped) | empty: every environment in `gs://<PROJECT_ID>-bootstrap-envs/` |
| `_RUN_E2E` | `Y` adds the data pipeline section | off |
| `_STRICT` | `Y` also fails the build on warnings | off |
| `_REPORT_METRICS` | `Y` writes the counts to Cloud Monitoring | **on** |

`_RUN_E2E=Y` submits one more build per environment, which runs the sample clients as `VEHICLE001` and `VEHICLE002`. On the first run those two identities are created permanently (see [Test Clients and Simulators](#test-clients-and-simulators)).

`Read-only` without `--e2e` and `--report-metrics`. The script can also be run locally, provided `kubectl` can reach the cluster:

```bash
<REPO_ROOT>/iac/bootstrapping/tools/platform-health-check.sh --env-file <REPO_ROOT>/iac/bootstrapping/.bootstrap_env
<REPO_ROOT>/iac/bootstrapping/tools/platform-health-check.sh --env-file gs://<PROJECT_ID>-bootstrap-envs/<name>.bootstrap_env --strict
```

### Interpreting the results

The run ends with one line per environment:

```
ENVIRONMENT                      PASS   WARN   FAIL
my-environment                     41      0      0
```

Evaluate the WARN and FAIL columns. The PASS count varies by installation, since a local PKI platform has fewer certificates and endpoints to check. The script exits `0` if nothing failed and `1` on any FAIL, or on any WARN with `--strict`. Each FAIL line names the component. See [Troubleshooting](#troubleshooting).

### Scheduling and monitoring

When the repository is connected to Cloud Build (`CLOUDBUILD_REPO_RESOURCE` is set in `.bootstrap_env`), Terraform creates:

- the `platform-health-check` trigger ([`iac/terraform/cloudbuild.tf`](../iac/terraform/cloudbuild.tf)),
- a Cloud Scheduler job that runs the trigger at 00:00, 08:00 and 16:00 UTC over every environment in the bucket, with metrics on and the end-to-end check off ([`iac/terraform/scheduler.tf`](../iac/terraform/scheduler.tf)), and
- the **Platform Health Check** dashboard in Cloud Monitoring: PASS/WARN/FAIL counts per environment and section, and one entry per open failure ([`iac/terraform/monitoring.tf`](../iac/terraform/monitoring.tf)).

Without the repository connection, none of these resources is created and the platform is not checked on a schedule. To enable them, connect the repository under Cloud Build → Repositories and run [`iac/bootstrapping/tools/setup-cloudbuild-triggers.sh`](../iac/bootstrapping/tools/setup-cloudbuild-triggers.sh).

## Operational Tooling

The scripts in [`iac/operating/`](../iac/operating/) run from an operator workstation against a single Google Cloud project.

### Maintenance schedule

| Frequency | Task | Tool |
|---|---|---|
| Before each bootstrap | Validate that the project can host a platform | [`iac/operating/nexus-preflight.sh`](../iac/operating/nexus-preflight.sh) |
| After each bootstrap or redeployment | Review the health-check summary | [`iac/bootstrapping/tools/platform-health-check.sh`](../iac/bootstrapping/tools/platform-health-check.sh) |
| Weekly (remote PKI) | Review certificate expiry and renew certificates due within 7 days | [`iac/operating/nexus-cert-status.sh`](../iac/operating/nexus-cert-status.sh) |
| On demand | Provision a Keycloak client or FleetView user | `iac/operating/keycloak-provision-client.sh`, `iac/operating/keycloak-provision-fleet-user.sh` |
| After each teardown | Confirm that no resources remain | [`iac/operating/nexus-preflight.sh`](../iac/operating/nexus-preflight.sh), [`iac/operating/nexus-scan-gcp.sh`](../iac/operating/nexus-scan-gcp.sh) |
| Periodically | Identify partial or orphaned environments that still incur cost | [`iac/operating/nexus-scan-gcp.sh`](../iac/operating/nexus-scan-gcp.sh) |

### Preflight validation

`Read-only`. `nexus-preflight.sh` determines whether a platform can be bootstrapped into a project. It validates:

- the gcloud account, and the application-default credentials Terraform uses,
- local tools, billing, required APIs, and the caller's permissions,
- the Cloud Build GitHub connection, and
- on remote PKI, the Cloud DNS zone.

It also reports leftovers from earlier environments: clusters, databases, secrets and Terraform state.

```bash
<REPO_ROOT>/iac/operating/nexus-preflight.sh <PROJECT_ID>
<REPO_ROOT>/iac/operating/nexus-preflight.sh <PROJECT_ID> --region europe-west4 --pki remote
<REPO_ROOT>/iac/operating/nexus-preflight.sh <PROJECT_ID> --json
<REPO_ROOT>/iac/operating/nexus-preflight.sh <PROJECT_ID> --require-clean
```

Each check reports `OK`, `WARN`, `FAIL` or `UNKNOWN`. `UNKNOWN` indicates that a check could not be performed, typically due to a missing read permission. The exit status is:

- `0`: ready.
- `1`: at least one FAIL, so a bootstrap will not succeed.
- `2`: ready, with WARN or UNKNOWN results.

`--require-clean` turns three leftover warnings into failures: project in use, leftover secrets, and leftover Terraform state. Use this flag in automation and after a teardown. Two warnings are deliberately not escalated, because they reflect permanent conditions rather than leftovers: a missing Cloud Build GitHub connection, and DNS delegation, which the script cannot check from inside the project.

### Environment inventory

`Read-only`. `nexus-scan-gcp.sh` reports whether a platform is deployed in a project, and whether it is complete.

```bash
<REPO_ROOT>/iac/operating/nexus-scan-gcp.sh                  # every project the account can see
<REPO_ROOT>/iac/operating/nexus-scan-gcp.sh <PROJECT_ID> ... # named projects only
<REPO_ROOT>/iac/operating/nexus-scan-gcp.sh --json
```

| Verdict | Meaning |
|---|---|
| `COMPLETE` | GKE, Cloud SQL, Bigtable and the Nexus secrets are all present |
| `PARTIAL` | some Nexus resources, but not a working platform: a failed bootstrap, an unfinished teardown, or leftovers |
| `EMPTY` | no Nexus resources |
| `FOREIGN` | substantial non-Nexus resources only |
| `BLOCKED` | on the do-not-touch list, so it is not inspected |

After a teardown, `PARTIAL` is expected: the `<PROJECT_ID>-bootstrap-envs` bucket keeps the archived environment file, and preserved CA pools also count. `PARTIAL` after a failed bootstrap requires action, because the project incurs cost for resources that serve no platform.

### Certificate management

`nexus-cert-status.sh` reports when the five platform TLS certificates expire: `KEYCLOAK_TLS_CRT`, `REGISTRATION_SERVER_TLS_CERT`, `FLEETVIEW_TLS_CRT`, `FACTORY_HELPER_TLS_CERT` and `NATS_LEAF_TLS_CERT`. It reads the environment from `iac/bootstrapping/.bootstrap_env`.

```bash
<REPO_ROOT>/iac/operating/nexus-cert-status.sh                   # read-only: days left for all five
<REPO_ROOT>/iac/operating/nexus-cert-status.sh --warn-days 14    # read-only: warn earlier (default 7)
<REPO_ROOT>/iac/operating/nexus-cert-status.sh --renew <NAME>    # state-changing: renews one certificate after confirmation
```

**Remote PKI.** Certificate Authority Service issues all five for 30 days. No automated renewal is in place. Approximately one month after the last deployment, vehicles can no longer obtain a token. The health check and this script both warn 7 days ahead.

**Local PKI.** The platform signs its own certificates for one year. `FLEETVIEW_TLS_CRT` and `FACTORY_HELPER_TLS_CERT` are not issued, and the script reports `not issued with local PKI` for them.

`--renew` re-runs the Cloud Build pipeline that owns the certificate, which restarts the service using it, then checks the status again. [`iac/cloudbuild/deploy-all.yaml`](../iac/cloudbuild/deploy-all.yaml) must not be used for certificate renewal, as it redeploys the entire platform.

Vehicle certificates are outside the scope of this script. By default, operational certificates last 90 days (`OPERATIONAL_CERT_VALIDITY`) and factory certificates from the factory helper 730 days (`FACTORY_HELPER_CERT_VALIDITY_DAYS`). Both lifetimes are set in `.bootstrap_env`. With local PKI, the script [`generate-factory-cert.sh`](../iac/operating/clients/generate-factory-cert.sh) signs factory certificates for a fixed 365 days.

### Component updates

`State-changing`, `Billable build`. The version of a component changes only in the file named under "Pinned in" in [Components and images](#components-and-images). To roll out a new version:

1. Change the version in that file.
2. Deploy the component with its pipeline. `gcloud builds submit` uploads the working tree, not the last commit. Pass the substitutions that [`deploy-all.yaml`](../iac/cloudbuild/deploy-all.yaml) passes to the same pipeline, with the values from the environment's `.bootstrap_env`. For Keycloak:

   ```bash
   gcloud builds submit <REPO_ROOT> \
     --config=<REPO_ROOT>/iac/cloudbuild/deploy-keycloak.yaml \
     --project=<PROJECT_ID> --region=<REGION> \
     --substitutions=^::^_ARCH=<ARCH>::_PKI_STRATEGY=<PKI_STRATEGY>::_BASE_DOMAIN=<BASE_DOMAIN>::_HELM_ACTION=sync::_REGION=<REGION>
   ```

   Without substitutions, a pipeline uses its own defaults, for example `_PKI_STRATEGY: "local"` and `_ARCH: "arm64"` ([`deploy-keycloak.yaml`](../iac/cloudbuild/deploy-keycloak.yaml), `substitutions`). They can differ from the environment. `deploy-all.yaml` passes `_REGION` only as the Cloud Build `--region`, not as a substitution, so the example sets `_REGION` explicitly. Only the public-PKI publish steps read it, and its default is `europe-west4`.
3. Run the [platform health check](#running-the-health-check).

[`deploy-all.yaml`](../iac/cloudbuild/deploy-all.yaml) must not be used for a single component, because it redeploys the whole platform.

### Identity and access management

Two scripts manage the `sdv-telemetry` realm through the Keycloak Admin REST API.

- **Address:** `https://keycloak.<BASE_DOMAIN>:8443` on remote PKI. On local PKI, `https://<KEYCLOAK_IP>:8443`, where the IP comes from `kubectl get svc keycloak -n base-services`.
- **Admin password:** taken from `KEYCLOAK_ADMIN_PASSWORD` when set. Otherwise pass `--project <GCP_PROJECT>` and the script reads the `KEYCLOAK_ADMIN_PASSWORD` secret from Secret Manager in that project, not the gcloud default, which may point elsewhere.

The bootstrap already runs `keycloak-provision-client.sh` and `keycloak-provision-fleet-user.sh` ([`iac/cloudbuild/deploy-keycloak.yaml`](../iac/cloudbuild/deploy-keycloak.yaml)), so a fresh platform has `factory-operator` and `nexus-fleet` in place. Run those scripts manually only to provision additional clients or users, or to repair a realm.

`State-changing`. `keycloak-provision-client.sh` creates or updates a client that signs in with the `client_credentials` grant, and can give it a realm role. The bootstrap creates `factory-operator` this way and stores its secret as `FACTORY_OPERATOR_CLIENT_SECRET`. The remote PKI vehicle launcher uses it.

```bash
<REPO_ROOT>/iac/operating/keycloak-provision-client.sh https://keycloak.<BASE_DOMAIN>:8443 sdv-telemetry <client-id> \
  --role <realm-role> --project <PROJECT_ID>
```

`State-changing`. `keycloak-provision-fleet-user.sh` creates a FleetView group and a login user, both named `nexus-fleet` by default. FleetView decides access by group membership, and the realm ships with no group and no login user. Its only user, `service-account-car`, is the service account of the `car` client. The bootstrap creates the default pair and stores the initial password as `NEXUS_FLEET_INITIAL_PASSWORD`.

```bash
<REPO_ROOT>/iac/operating/keycloak-provision-fleet-user.sh https://keycloak.<BASE_DOMAIN>:8443 sdv-telemetry \
  --user <name> --group <name> --project <PROJECT_ID>

gcloud secrets versions access latest --secret=NEXUS_FLEET_INITIAL_PASSWORD --project=<PROJECT_ID>    # read-only
```

The initial password is single-use: Keycloak enforces a password change at first login. The script sets a password only when it creates the user, so running it again never resets a password someone has chosen.

Both scripts write the client secret or password to standard output. Do not paste this output into shared logs, tickets or chat.

### NATS inspection with nats-box

The NATS Helm chart deploys `nats-box` beside the hub: Deployment `nats-box` in `base-services`, image `natsio/nats-box:0.19.7`, with the [NATS command-line tool](https://docs.nats.io/using-nats/nats-tools/nats_cli). Its default context connects to the hub at `nats://nats`. The hub refuses a connection without credentials: auth-callout receives it and finds no token.

`Read-only`. Show the next five telemetry messages as the user `connector`, which may subscribe to `telemetry.>` ([`nats.yaml.gotmpl`](../iac/helm/helmfile.d/nats.yaml.gotmpl)). The password goes from Secret Manager to the pod through standard input, not on the command line:

```bash
gcloud secrets versions access latest --secret=NATS_CONNECTOR_PASSWORD --project=<PROJECT_ID> |
  kubectl exec -i -n base-services deploy/nats-box -- \
  sh -c 'read -r NATS_PASSWORD; export NATS_PASSWORD; nats sub "telemetry.>" --user connector --count 5 --headers-only'
```

Each message shows its subject, and with it the VIN. The payload is a protocol buffer: without `--headers-only`, the tool prints it as raw bytes.

### Logs

GKE Autopilot sends the output of every container to Cloud Logging ([Autopilot overview](https://cloud.google.com/kubernetes-engine/docs/concepts/autopilot-overview): "Autopilot clusters already have Cloud Logging, Cloud Monitoring, and Google Cloud Managed Service for Prometheus enabled"). `kubectl logs` shows the same output for pods that still run.

| Workload | Kind | Namespace |
|---|---|---|
| `keycloak` | Deployment | `base-services` |
| `nats` (pod `nats-0`), `nats-box` | StatefulSet, Deployment | `base-services` |
| `nats-auth-callout` | Deployment | `base-services` |
| `nats-bigtable-connector` | Deployment | `base-services` |
| `registration-server` | Deployment | `base-services` |
| `vin-registry` | Deployment | `base-services` |
| `factory-helper`, remote PKI only | Deployment | `factory` |
| `data-web-client` (FleetView) | Deployment | `sample-services` |
| `external-dns`, remote PKI only | Deployment | `external-dns` |

`Read-only`. The last hour of one workload, from the cluster and from Cloud Logging:

```bash
kubectl logs -n base-services deploy/nats-auth-callout --since=1h
gcloud logging read 'resource.type="k8s_container" AND resource.labels.namespace_name="base-services" AND resource.labels.pod_name:"nats-auth-callout"' \
  --project=<PROJECT_ID> --freshness=1h --limit=50
```

Cloud Logging keeps the logs of pods that were replaced, so it is the place to look after a restart.

Bootstrap, deploy and health-check runs log to Cloud Build: Cloud Build → History, or `gcloud builds log <BUILD_ID> --project=<PROJECT_ID> --region=<REGION>`.

auth-callout and Keycloak log at `DEBUG` by default ([`nats-auth-callout.yaml.gotmpl`](../iac/helm/helmfile.d/nats-auth-callout.yaml.gotmpl), `LOG_LEVEL`; [`keycloak/values.yaml`](../iac/helm/keycloak/values.yaml), `logLevel`).

### Resource protection policy

`nexus-policy.sh` defines the projects and resources that the scan and force-cleanup tools must exclude. It only sets variables and executes nothing.

| Variable | Effect |
|---|---|
| `BLOCKED_PROJECTS` | never scanned or cleaned |
| `PROTECTED_DNS_ZONES` | every record in these zones survives a cleanup |
| `PROTECTED_VMS_PROJECTS` | Compute Engine instances here are never deleted |
| `NEXUS_DNS_RECORD_PREFIXES` | the only records a cleanup deletes from other zones: `nats`, `keycloak`, `registration`, `fleetview`, `factory`, `external-dns` |

The lists ship empty. Installation-specific entries belong in `nexus-policy.local.sh` in the same directory, which the tools load when present. This file names real projects and must not be published.

## Test Clients and Simulators

The test clients emulate vehicles: each registers with the platform, obtains an access token and publishes telemetry. What they publish and how it is stored is covered in [Client Registration and Data Transmission](site/src/content/docs/getting-started/clients.mdx).

> `Irreversible`. Each new VIN is issued a genuine operational certificate and is recorded permanently in the VIN registry and cannot be deleted. On local PKI, `make` also writes the factory CA private key to `cloud/registration/pki/factory-ca/ca.key.pem` on your machine.

The clients reuse a valid certificate and token from earlier runs, so repeated runs with the same VIN create no additional identity.

### End-to-end verification in Cloud Build

`Billable build`, `Irreversible` on first run. `run-sample-clients.yaml` runs both clients, the Go client as `VEHICLE001` and the Python client as `VEHICLE002`. It then waits up to about 90 seconds for a Bigtable row newer than the build's start for each VIN, and fails if either is missing. The health check's `--e2e` section runs this build.

```bash
gcloud builds submit <REPO_ROOT> \
  --config=<REPO_ROOT>/iac/cloudbuild/run-sample-clients.yaml \
  --project=<PROJECT_ID> --region=<REGION> \
  --substitutions=_BOOTSTRAP_ENV_GCS_PATH=gs://<PROJECT_ID>-bootstrap-envs/<name>.bootstrap_env
```

### Go client

`Irreversible` for new VINs. `make all` in `<REPO_ROOT>/iac/operating/clients/vehicle-client/` reads `<REPO_ROOT>/iac/bootstrapping/.bootstrap_env`, generates the protobuf code, fetches the CA material on local PKI, builds the binary and runs it:

```bash
cd <REPO_ROOT>/iac/operating/clients/vehicle-client/

# local PKI
make all
./run-vehicle-client.sh --vin <VIN> --interval 2

# remote PKI: the factory helper issues the factory certificate
./run-vehicle-client-factory.sh --vin <VIN> --interval 2 --base-domain <BASE_DOMAIN>
```

The factory launcher builds the binary if it is missing. Unless `FACTORY_OPERATOR_CLIENT_SECRET` is already set, it reads that secret from Secret Manager. Both launchers accept `--message-type`. The factory launcher also accepts `--client-id` for a client other than `factory-operator`. Without `--vin`, the VIN is `VEHICLE001`.

### Python client and simulators

`Irreversible` for new VINs. `make all` in `<REPO_ROOT>/iac/operating/clients/python/` generates the protobuf bindings, downloads the server certificates (plus the factory CA on local PKI), and starts the client with `uv`:

```bash
cd <REPO_ROOT>/iac/operating/clients/python/
make all
```

The simulators run with `uv` from [`iac/operating/clients/python/`](../iac/operating/clients/python/):

| Command | What it does |
|---|---|
| `uv run simple-sim` | replays the previous simulation run |
| `uv run vss-sim` and `uv run vss-vapp` | the simulator writes signals to a VSS data broker (Eclipse Kuksa), and the vApp forwards them to the platform |
| `uv run vss-bridge-sim` | simulator and forwarder in one process |
| `uv run vhal-sim` | HTTP server on port 8080. `GET /simulations` lists the scenarios. `POST /start-simulation/<name>` starts one, such as `normal-battery` or `sick-battery` |

### Data verification

- **FleetView** shows the vehicle and its telemetry. It is at `https://fleetview.<BASE_DOMAIN>` on remote PKI, and at the load balancer IP on port 3000 on local PKI. Sign in with a user from [Identity and access management](#identity-and-access-management). The telemetry view shows the last hour, so a vehicle that last reported earlier shows an empty table.
- **The VIN registry** lists every issued identity. It is cluster-internal: use `kubectl port-forward` and a Keycloak access token.

## Decommissioning

Teardown is covered in [Platform Teardown](site/src/content/docs/getting-started/teardown.mdx). [`iac/bootstrapping/teardown-platform.sh`](../iac/bootstrapping/teardown-platform.sh) deletes the GKE workloads, runs `terraform destroy`, and deletes the public PKI bucket and the Terraform state bucket. All telemetry in Bigtable is lost.

`Irreversible`. The Cloud Build route runs the same script without prompts:

```bash
gcloud builds submit <REPO_ROOT> \
  --config=<REPO_ROOT>/iac/cloudbuild/teardown-platform.yaml \
  --project=<PROJECT_ID> --region=<REGION> \
  --substitutions=_BOOTSTRAP_ENV_GCS_PATH=gs://<PROJECT_ID>-bootstrap-envs/<name>.bootstrap_env
```

| Substitution | `teardown-platform.yaml` | `test-environments.yaml` default |
|---|---|---|
| `_PRESERVE_CAS` | `Y`: keep CA pools | `N`: delete |
| `_PRESERVE_DNS` | `Y`: keep the Cloud DNS zone | `N`: delete |

A single teardown keeps the CA pools and the DNS zone, because another environment in the project may still use them. The test matrix (`nexus-matrix.sh`) submits `_PRESERVE_DNS=Y` and `_PRESERVE_CAS=N`, so it deletes the CA pools and keeps the DNS zone. Terraform creates the zone only when `EXISTING_DNS_ZONE` is empty, so it destroys only a zone the bootstrap created. Records are handled differently: with `_PRESERVE_DNS=N`, teardown deletes every record except NS and SOA in the zone named after `BASE_DOMAIN` (dots replaced by dashes), if that zone exists, even one the bootstrap did not create. A deleted zone has to be delegated again at the registrar, so keep `_PRESERVE_DNS=Y` unless you mean to remove it.

After the teardown, the build removes `DEPLOYMENT_SUFFIX` from the environment file and moves the file to `archive/` in the same bucket. The scheduled health check stops checking it, and the file can still be used to bootstrap the environment again with fresh resource names.

### Post-teardown verification

`Read-only`. A successful teardown does not guarantee an empty project. Verify the project state:

```bash
<REPO_ROOT>/iac/operating/nexus-preflight.sh <PROJECT_ID> --require-clean
<REPO_ROOT>/iac/operating/nexus-scan-gcp.sh <PROJECT_ID>     # expect PARTIAL: the bootstrap-envs bucket keeps the archived environment file
```

### Forced resource cleanup

`Irreversible`. `nexus-force-cleanup.sh` removes resources that Terraform can no longer manage. That covers resources whose Terraform state is lost or untrusted, the remains of a bootstrap that stopped halfway, and CA pools from earlier generations that no `.bootstrap_env` names. A normal teardown deletes only the CA pools named in the current file. Without `--apply`, the script performs a dry run and only lists the resources it would delete:

```bash
<REPO_ROOT>/iac/operating/nexus-force-cleanup.sh --project <PROJECT_ID>                        # dry run
<REPO_ROOT>/iac/operating/nexus-force-cleanup.sh --project <PROJECT_ID> --apply
<REPO_ROOT>/iac/operating/nexus-force-cleanup.sh --project <PROJECT_ID> --only ca-pools,dns --apply
<REPO_ROOT>/iac/operating/nexus-force-cleanup.sh --project <PROJECT_ID> --keep-tfstate --apply    # keeps the Terraform state bucket; the bootstrap-envs and public PKI buckets are still deleted
```

`--only` takes any of `triggers`, `gke`, `bigtable`, `sql`, `secrets`, `artifacts`, `dns`, `network`, `ca-pools`, `scheduler`, `service-accounts` and `buckets`. The script never modifies:

- blocked projects,
- Compute Engine instances, which no bootstrap creates,
- DNS zones themselves, and
- DNS records outside the Nexus prefixes in [Resource protection policy](#resource-protection-policy).

Each step is checked and counted on its own, so one failed deletion does not hide the others.

## Troubleshooting

| Symptom | Cause | Resolution |
|---|---|---|
| Bootstrap build failed, but its log ends with `Nexus SDV platform bootstrapping successfully completed!` | The platform is up, but the health-check build it started found a problem | Open that build in Cloud Build → History and read its FAIL lines |
| Vehicles cannot register or get a token, with TLS errors from Keycloak or the registration server | A platform certificate expired (remote PKI, 30 days) | [`iac/operating/nexus-cert-status.sh`](../iac/operating/nexus-cert-status.sh), then `--renew <NAME>` |
| An endpoint does not answer | Pods in `base-services` are not ready, or the Autopilot cluster is `RECONCILING` or `PROVISIONING` | `kubectl get pods -n base-services`. A reconciling cluster recovers in minutes, so do not redeploy |
| `nats-0` stays in `ContainerCreating`, or a NATS deploy fails at the StatefulSet with `updates to statefulset spec … Forbidden` | The NATS store still has its disk from before 2026-10-08 | `kubectl -n base-services delete statefulset nats` and `kubectl -n base-services delete pvc nats-js-nats-0`, then deploy NATS again ([`iac/helm/nats/README.md`](../iac/helm/nats/README.md)) |
| A required API is disabled | It was turned off, or the project was recreated | Enable it. The preflight lists the required APIs |
| The end-to-end check fails with `Not all expected VINs were found in BigTable` | The clients published, but the NATS-Bigtable connector wrote nothing | Check the connector pod in `base-services` |
| FleetView shows a vehicle with an empty telemetry table | The view shows the last hour only | Widen the time range |
| FleetView rejects `NEXUS_FLEET_INITIAL_PASSWORD` | The password was already changed at a first login | Reset it in the Keycloak admin console, or add a user with [`iac/operating/keycloak-provision-fleet-user.sh`](../iac/operating/keycloak-provision-fleet-user.sh) `--user <name>` |
| No scheduled runs, and the Platform Health Check dashboard is empty | The repository is not connected to Cloud Build, so no trigger or schedule exists | Connect it, then run [`iac/bootstrapping/tools/setup-cloudbuild-triggers.sh`](../iac/bootstrapping/tools/setup-cloudbuild-triggers.sh) |
| A bootstrap fails on resources that already exist | Leftovers from an earlier environment | [`iac/operating/nexus-preflight.sh`](../iac/operating/nexus-preflight.sh) `--require-clean` names them. Remove them with [`iac/operating/nexus-force-cleanup.sh`](../iac/operating/nexus-force-cleanup.sh) |

## Integration Testing

`Billable build`, `Irreversible`. `nexus-matrix.sh` is the integration test for the platform code itself, intended for Nexus developers rather than operators of a running platform. It submits [`iac/cloudbuild/test-environments.yaml`](../iac/cloudbuild/test-environments.yaml), which bootstraps and tears down one environment per shape, one after another:

| PKI | Architecture | Region |
|---|---|---|
| `local` | arm64 | europe-west4 |
| `remote` | amd64 | europe-west3 |
| `remote` | arm64 | europe-west4 |
| `local` | amd64 | europe-west3 |

```bash
<REPO_ROOT>/iac/operating/nexus-matrix.sh --project <PROJECT_ID> --dry-run
<REPO_ROOT>/iac/operating/nexus-matrix.sh --project <PROJECT_ID> [--prefix <prefix>]
```

Before submitting, the script:

1. prints the branch, commit and number of uncommitted changes, because `gcloud builds submit` uploads the working tree, not the commit.
2. refuses to start while other builds are running in the project, because two bootstraps would clash over Terraform state, Cloud SQL names and the Bigtable instance.
3. continues the numbering already in the bucket, archive included, because Cloud SQL keeps a deleted instance's name reserved for about a week.
4. writes a fresh `.bootstrap_env` for each shape, because a copied file can still name CA pools an earlier teardown deleted.
5. archives the previous run's files and submits with `_PRESERVE_DNS=Y` and `_PRESERVE_CAS=N`.

The remote shapes need a public Cloud DNS zone in the project and are skipped without one. If a bootstrap fails, its environment is still torn down and the run moves on. If a teardown fails, the run stops, because the next environment would clash with what was left.

To test a different set of environments, put their `.bootstrap_env` files in one Cloud Storage directory and submit `test-environments.yaml` with `_BOOTSTRAP_ENVS_DIR=gs://<bucket>/<dir>/`.

## Tooling Reference

| Tool | Purpose | Classification | Requirements |
|---|---|---|---|
| [`iac/bootstrapping/tools/platform-health-check.sh`](../iac/bootstrapping/tools/platform-health-check.sh) | Environment health by section, exit 0/1 | `Read-only`. `--e2e` and `--report-metrics` are state-changing | `gcloud`, `kubectl`, `openssl`, `curl`, `jq` for metrics |
| [`iac/cloudbuild/platform-health-check.yaml`](../iac/cloudbuild/platform-health-check.yaml) | The health check in Cloud Build, metrics on by default | `Billable build` | environment file in Cloud Storage |
| [`iac/cloudbuild/run-sample-clients.yaml`](../iac/cloudbuild/run-sample-clients.yaml) | Both sample clients plus a Bigtable read-back | `Billable build`, `Irreversible` on first run | environment file in Cloud Storage |
| [`iac/operating/nexus-preflight.sh`](../iac/operating/nexus-preflight.sh) | Whether a platform can be bootstrapped here, exit 0/1/2 | `Read-only` | `gcloud`, `curl` |
| [`iac/operating/nexus-scan-gcp.sh`](../iac/operating/nexus-scan-gcp.sh) | Is a platform deployed here, and complete | `Read-only` | `gcloud` |
| [`iac/operating/nexus-cert-status.sh`](../iac/operating/nexus-cert-status.sh) | Expiry of the five platform certificates, `--renew` for renewal | `Read-only`. `--renew` is state-changing | `gcloud`, `openssl`, `.bootstrap_env` |
| [`iac/operating/keycloak-provision-client.sh`](../iac/operating/keycloak-provision-client.sh) | `client_credentials` client with optional realm role | `State-changing` | Keycloak admin password |
| [`iac/operating/keycloak-provision-fleet-user.sh`](../iac/operating/keycloak-provision-fleet-user.sh) | FleetView group and login user | `State-changing` | Keycloak admin password |
| [`iac/operating/nexus-force-cleanup.sh`](../iac/operating/nexus-force-cleanup.sh) | Removes what Terraform cannot, dry run without `--apply` | `Irreversible` | `gcloud` |
| [`iac/operating/nexus-policy.sh`](../iac/operating/nexus-policy.sh) | Do-not-touch lists for scan and cleanup | `Configuration` | none |
| [`iac/operating/nexus-matrix.sh`](../iac/operating/nexus-matrix.sh) | Four-shape bootstrap and teardown test | `Billable build`, `Irreversible` | `gcloud`, a project with no running builds |
| [`iac/operating/dependabot-public-report.sh`](../iac/operating/dependabot-public-report.sh) | Which Dependabot pull requests on the public repository the next release sync resolves (release maintenance) | `Read-only` | `gh`, `git`, `python3` |
