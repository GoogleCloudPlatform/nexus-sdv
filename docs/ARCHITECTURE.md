# Architecture & Core Concepts

Nexus SDV is a cloud-native reference implementation designed to bridge the gap between in-vehicle software and scalable automotive backends. It provides a modular foundation for building, securing, and scaling vehicle platforms on Google Cloud.

## Contents

- [System Context and Scope](#system-context-and-scope)
  - [Actors and boundaries](#actors-and-boundaries)
  - [High-Level Architecture](#high-level-architecture)
  - [Delivery, Security and Services](#delivery-security-and-services)
- [Vehicle Lifecycle](#vehicle-lifecycle)
  - [Factory Process in Production](#factory-process-in-production)
  - [Identity Management](#identity-management)
  - [Telemetry Path](#telemetry-path)
- [Security](#security)
  - [Remote and Local PKI](#remote-and-local-pki)
  - [Platform security](#platform-security)
- [Reference](#reference)
  - [Building blocks](#building-blocks)
  - [NATS subjects](#nats-subjects)
  - [Interface definitions](#interface-definitions)
  - [Glossary](#glossary)

## System Context and Scope

Nexus SDV connects edge clients, such as vehicles, with a messaging cloud on Google Cloud. This chapter names the actors, the boundaries of Nexus SDV and its parts.

### Actors and boundaries

| Actor | Role | What Nexus SDV contains for it |
|---|---|---|
| OEM / factory | Gives each vehicle its first identity | Only a prototype factory solution. The production process belongs to the OEM. Refer to [Factory Process in Production](#factory-process-in-production) |
| Vehicle (edge client) | Registers and publishes telemetry | Test clients that take the role of the vehicle. Refer to [Vehicle](#vehicle) |
| Platform operator | Installs and operates a platform | One Cloud Build pipeline installs a complete platform, and one removes it. Operating tools and agentic skills. Refer to [Delivery and operation](#delivery-and-operation) |
| Service developer / data consumer | Builds on the data | Sample services, FleetView, and Bigtable as the integration point. The bootstrap does not set up other consumers such as BigQuery or Looker |

### High-Level Architecture

Nexus SDV connects three zones, the vehicle, the connectivity layer and the cloud backend in a single flow. A vehicle obtains an operational identity, authenticates to the NATS hub and publishes telemetry. The platform stores that telemetry in Bigtable and exposes it through FleetView. The factory issues the vehicle's first identity outside the platform.

![Nexus SDV high-level architecture](assets/architecture/architecture-high-level.svg)

#### Vehicle

The platform has test clients that verify the most important endpoints of a running Nexus SDV instance. They take the role of the vehicle: they do the factory process, connect to NATS with mTLS and an access token, and publish telemetry. The platform health check uses them. The clients are written in Go and Python and live in [`iac/operating/clients/vehicle-client/`](../iac/operating/clients/vehicle-client/) and [`iac/operating/clients/python/`](../iac/operating/clients/python/). The Python client publishes the Nexus `TelemetryMessage`, the Go client the AAOS SDV `MetricsReport` (and `TelemetryMessage`). Refer to [Identity Management](#identity-management) for the credentials and their issuers.

#### Nexus Cloud Platform

The cloud backend runs on Google Kubernetes Engine (GKE) Autopilot. The bootstrap provisions arm64 nodes by default and also supports amd64. arm64 (Google Axion) gives a better cost/performance ratio and energy efficiency than x86 for this workload.

- **Identity management**: The registration server authenticates the vehicle by its factory certificate over mTLS, signs the vehicle's certificate signing request with the registration CA and returns the operational certificate. It also reports the VIN to the VIN registry. [Keycloak](https://www.keycloak.org/), an open-source identity and access management server, issues OAuth 2.0 access tokens: to vehicles that authenticate with their operational certificate, and to the users of FleetView.
- **Messaging**: [NATS](https://nats.io/), an open-source messaging system, routes messages by subject, a dot-separated topic such as `telemetry.<vin>`. Vehicles publish to the NATS hub, and platform services subscribe to the subjects they process. Each NATS connection has its own nkey, which the hub creates when the client connects. The hub accepts the connection only when auth-callout validates the client's OAuth 2.0 access token. auth-callout then issues a NATS user for that nkey: a JWT that sets the subjects the client may use and is valid for a limited time. Refer to [Identity Management](#identity-management).
- **Data path**: The NATS-Bigtable connector, a Wombat stream processor, subscribes to the NATS subjects `telemetry.>`, `telemetry-generic.>` and `telemetry-aaos-sdv.>`. It decodes each message and writes the readings to Bigtable, which stores them by vehicle and timestamp, so any consumer can reconstruct a vehicle's last-known signal state. FleetView reads the same table directly and presents the data in a browser.

Bigtable is also the integration point to other Google Cloud services: BigQuery, Looker and Gemini Enterprise Agent Platform can use it for analytics and AI workloads. The bootstrap does not set up these integrations.

#### Factory

The factory gives each vehicle its first identity. A Nexus SDV platform includes a factory solution only for prototypes: `factory-helper` (remote PKI) or a script (local PKI) issues the factory certificates, and a factory CA that the bootstrap creates signs them. Its only purpose is that a new platform runs from the start. With it, the whole platform can be experienced and tested, and new functions can be developed on it. The prototype factory solution is a template for a minimal factory solution: operators of a production platform may adopt it or develop it further for their factory. In production, the factory belongs to the OEM. Refer to [Factory Process in Production](#factory-process-in-production).

In this reference implementation, `factory-helper` stands in for the factory's **identity-issuance function**; it is not a complete model of an OEM factory. It lets an authorized caller request a factory certificate for a vehicle without granting that caller Google Cloud access. The caller can provide a certificate signing request, keeping the vehicle's private key outside the helper, or request that the helper generate the identity.

For the two PKI strategies, refer to [Remote and Local PKI](#remote-and-local-pki).

### Delivery, Security and Services

Infrastructure-as-code and operating tools support platform deployment and maintenance. Cloud security infrastructure protects platform workloads, and sample services demonstrate how to use platform data.

![Delivery, security and services](assets/architecture/architecture-beyond-platform.svg)

For platform security, refer to [Platform security](#platform-security).

#### Delivery and operation

| Block | What it is | Where |
|---|---|---|
| Infrastructure as code | Terraform + Helm + Cloud Build provision the platform | [`iac/`](../iac/) |
| Operating tools | Preflight checks, certificate status and a test matrix across PKI strategy and node architecture | [`iac/operating/`](../iac/operating/) |
| Agentic skills | `nexus-install` and `nexus-operate` let a coding agent install a platform and operate it (health, certificate expiry, test telemetry, vehicle list) | [`.agents/plugins/nexus-sdv/skills/`](../.agents/plugins/nexus-sdv/skills/) |

#### Services

Sample services show how to build on Nexus. The [interface definitions](#interface-definitions) describe the core message schemas exchanged with the platform.

## Vehicle Lifecycle

The life of a vehicle on the platform has three steps: the factory gives it its first identity, the platform gives it an operational identity, and the vehicle publishes telemetry.

### Factory Process in Production

Nexus SDV expects that each vehicle leaves the factory with an identity. The OEM or the distributor implements the factory process. Nexus SDV specifies only what its result must provide:

- **Factory CA trust**: the registration server trusts the factory CA. It holds the public certificate of the factory CA and accepts only factory certificates that this CA signed.
- **Identity seed**: the subject of the factory certificate carries the vehicle identity, today `VIN:<vin> DEVICE:<device>`. At registration, the registration server checks that the CSR names the same identity. Refer to [Identity Management](#identity-management).
- **Private key on the vehicle**: the vehicle holds the factory certificate and its private key.

Nexus SDV needs only these artefacts. How the factory produces them is the OEM's decision. The recommendation is to create the key pair and the CSR on the vehicle's device during production, so that the private key never leaves the device.

![Factory process](assets/architecture/architecture-factory-sequence.svg)

| Element | Purpose | Depends on |
|---|---|---|
| Factory certificate | Proves the vehicle's identity at its first registration, over mTLS to the registration server. Carries the identity seed. | Signed by the factory CA. Its lifetime must exceed that of the operational certificates issued against it. |
| Factory CA | Signs the factory certificates. Its public certificate is the trust anchor of the registration server. | Belongs to the OEM. Each Nexus SDV instance that accepts the vehicles needs its public certificate. |

**Important:** The private key of the factory CA stays in the factory. A production Nexus SDV platform must not hold it. Only a non-production platform, for example for a prototype or an exploration, may hold it, as the prototype factory solution does.

### Identity Management

Identity management starts with the factory process: the vehicle holds its factory certificate, which includes its vehicle ID, and the registration server trusts the factory CA. Refer to [Factory Process in Production](#factory-process-in-production).

![Onboarding and first telemetry](assets/architecture/architecture-onboarding-sequence.svg)

1. The client sends a certificate signing request (CSR) with the common name `VIN:<vin> DEVICE:<device>` to the registration server, over mTLS with its factory certificate.
2. The registration server checks the factory certificate against the factory CA, and checks that the CSR names the same identity as the factory certificate. It returns the operational certificate together with the Keycloak and NATS endpoints, and reports the VIN to the VIN registry.
3. The client requests an access token from Keycloak with the `client_credentials` grant, over mTLS with its operational certificate.
4. Keycloak returns the access token.
5. The client connects to the NATS hub, presenting the token.
6. The hub forwards the token to auth-callout.
7. auth-callout validates the token against Keycloak's signing key, injected as a JWK set at deploy time, and returns the connection's subject permissions as a NATS user JWT.
8. The client publishes telemetry on `telemetry.<vin>`.

The VIN is fixed in the certificates at registration:

| Step | Credential | What is validated | What it carries | Code |
|---|---|---|---|---|
| Registration | Factory certificate | Signature, chain and expiry against the trusted factory CA. The CN must be `VIN:<vin> DEVICE:<device>` and match the CSR | Factory identity + VIN | [`registration/server/src/certificates.rs`](../cloud/registration/server/src/certificates.rs) |
| Issue | Operational certificate | Issued by the registration CA with the CN copied from the CSR | `VIN:<vin> DEVICE:<device>`, ClientAuth EKU, 90-day validity | [`registration/server/src/csr.rs`](../cloud/registration/server/src/csr.rs) |
| Token request | Operational certificate | The Keycloak `car` client uses an X.509 authenticator that matches the certificate's subject DN against a VIN and device pattern | VIN via subject DN | [`sdv-telemetry-realm.json`](../iac/helm/keycloak/files/sdv-telemetry-realm.json) |
| Token use | Access token (JWT) | auth-callout verifies the signature against Keycloak's JWK set | `azp=car` and realm roles. **The token does not carry the VIN** | [`auth-callout/main.go`](../cloud/auth-callout/main.go) |
| Connect | NATS user JWT | auth-callout derives the subject permissions from the realm roles in the token | No subject restriction for vehicles: the `car` client carries no role that grants subjects | [`auth-callout/main.go`](../cloud/auth-callout/main.go) |

A vehicle reaches the hub only with a valid access token, which requires its operational certificate. In release 1.2.2, the connection is not yet restricted to the subjects of its own vehicle: the client `car` carries no realm role that grants subjects, so auth-callout issues no subject restriction. A planned security upgrade of Nexus SDV restricts each connection to its own vehicle.

| Identity | Issued by | Verified by | Used for | Lifetime |
|---|---|---|---|---|
| Operational certificate | Registration server, signed with the registration CA | Keycloak | mTLS when the client requests an access token | 90 days. Set with `OPERATIONAL_CERT_VALIDITY` in `.bootstrap_env` |
| Access token | Keycloak | auth-callout | NATS connections, FleetView sign-in | 12 hours. Set with `accessTokenLifespan` in the Keycloak realm |
| NATS user JWT | auth-callout | NATS hub | Subject permissions of one NATS connection | 1 hour. Fixed in the auth-callout source code |

The registration CA signs the operational certificates. Keycloak trusts it: the Keycloak deployment loads its public certificate into the Keycloak truststore, and the `car` client accepts only operational certificates that it signed.

Keycloak keeps the platform's configuration in the realm `sdv-telemetry`. A realm holds the users, clients and roles. The client `car` is for vehicles: it authenticates a vehicle by its operational certificate instead of a secret, and issues the token with the `client_credentials` grant. The client `data-web-client` is for FleetView users, who sign in with the browser. Refer to the [Keycloak Server Administration Guide](https://www.keycloak.org/docs/latest/server_admin/).

### Telemetry Path

![Telemetry path](assets/architecture/architecture-telemetry-path.svg)

Test clients publish telemetry to the NATS hub on `telemetry.<vin>` or `telemetry-generic.<vin>` (see [NATS subjects](#nats-subjects)). The hub delivers each message to the NATS-Bigtable connector, which writes the readings to Bigtable. FleetView reads from the `telemetry` table.

Core NATS delivers a message only to the subscribers that are connected at that moment ([Core NATS](https://docs.nats.io/nats-concepts/core-nats)). Telemetry uses Core NATS subscriptions rather than a durable telemetry stream, so messages can be lost when the connector is disconnected. The connector enables local replay of negative acknowledgements, but this does not provide durable replay while disconnected. It logs and drops messages that fail processing, with no dead-letter queue.

#### Telemetry publication and query sequence

![Telemetry publication and query sequence](assets/architecture/architecture-telemetry-sequence.svg)

1. The test client publishes telemetry on `telemetry.<vin>`.
2. The NATS hub delivers the message to the NATS-Bigtable connector.
3. The connector decodes and normalizes the message, then writes its readings to Bigtable.
4. FleetView reads telemetry directly from Bigtable, recent readings first.
5. Bigtable returns the readings.

Each reading is stored in the `telemetry` table as follows:

| Element | Storage mapping |
|---|---|
| Row key | `<id>#<timestamp>`, with the timestamp in ISO 8601 format at nanosecond precision. The subject decides what `<id>` is:<br>• `telemetry.<vin>` (Nexus `TelemetryMessage`): the `device_id` field of the payload. It can differ from the VIN in the subject.<br>• `telemetry-generic.<vin>` (`MetricsReport` from the Go client) and `telemetry-aaos-sdv.<vin>` (`MetricsReport` from an AAOS vehicle): the VIN in the subject.<br>Readings with the same row key share a row. |
| Column family | `static` or `dynamic`. For Nexus telemetry, each reading's `data_type` selects the family. For AAOS-format reports, the connector maps each field to a family. |
| Column qualifier | The signal name, such as `battery.temperature` or `ENGINE_POWER`. |
| Cell value | The reading's value, stored as a string. |

For example, if a client sends a dynamic `battery.temperature` reading with value `25` for `VEHICLE001` at `2026-11-16T10:00:00.000000000Z`, the connector writes it to row `VEHICLE001#2026-11-16T10:00:00.000000000Z`, column `dynamic:battery.temperature`. A query by VIN finds Nexus telemetry only when the sender uses that VIN as its `device_id`.

## Security

Security covers the PKI that issues the certificates of vehicles and servers, and the protection of the platform itself.

### Remote and Local PKI

The bootstrap sets up the certificate authorities of the platform in one of two ways. `PKI_STRATEGY` in the environment file selects the way; `local` is the default.

- **Local PKI** is for a fast start. OpenSSL creates all CAs during the bootstrap, and no CA Service is necessary.
- **Remote PKI** is closer to production. Google Cloud Certificate Authority Service (CA Service) holds the CAs in CA pools.

#### Host names and server certificates

A client verifies the server certificate of each platform endpoint against the name or the address it connects to.

- **Local PKI:** clients connect to Keycloak and the registration server by IP address. Their server certificates carry the IP address of the load balancer as subject alternative name. When the address changes, the certificates must be issued again. The NATS leaf port gets the name `nats.<domain>`. Without a domain, it gets the placeholder `nats-leaf-node`, and the vehicle must set `NEXUS_CLOUD_NATS_NAME` to it.
- **Remote PKI:** every server certificate carries a DNS host name. This requires a domain with a Cloud DNS zone, in which external-dns publishes the host names. Keycloak has two host names: one for the browser sign-in of users, one for the mTLS authentication of vehicles.

#### The three CAs

| CA | Purpose | Local PKI | Remote PKI |
|---|---|---|---|
| Factory CA | Signs the factory certificates of the prototype factory solution | OpenSSL, self-signed, 10 years. The key is in Secret Manager. A script signs factory certificates with it, valid for 365 days. | CA Service pool. `factory-helper` requests factory certificates from it, valid for 730 days (`FACTORY_HELPER_CERT_VALIDITY_DAYS` in `.bootstrap_env`). An existing CA can be used instead (`EXISTING_FACTORY_CA`). |
| Registration CA | Signs the operational certificates | OpenSSL, self-signed, 10 years. The key is in Secret Manager. | Prepared in CA Service. The registration server still signs with an OpenSSL CA, as with local PKI. Refer to the open points. |
| Server CA | Signs the certificates of the platform's TLS and mTLS endpoints | OpenSSL, self-signed, 10 years | CA Service pool. Server certificates are valid for 30 days and do not renew automatically. |

In both ways, the registration server receives the public certificate of the factory CA, and Keycloak the public certificate of the registration CA.

#### Open points

- **Registration CA with remote PKI:** Terraform already creates the registration CA in CA Service. The registration server does not use it yet: it signs with a registration CA that the bootstrap creates with OpenSSL. The change of the registration server to CA Service is planned.
- **Tier of the CA pools:** the bootstrap creates all CA pools in the DevOps tier. This tier does not support listing, describing or revoking certificates. The Enterprise tier does. The tier is set when a pool is created and cannot be changed afterwards ([CA Service tiers](https://docs.cloud.google.com/certificate-authority-service/docs/tiers)). Thus a certificate from these pools ends only when it expires. This suits the server certificates (30 days), but not the factory certificates (730 days).
- **Factory CA in the platform:** in both ways, the factory CA is in the project of the platform. This is correct for the prototype factory solution only. Refer to [Factory Process in Production](#factory-process-in-production).

### Platform security

Platform security protects the platform itself: the transport security of its endpoints, its secrets, its workloads and its network. The identities of the vehicles are a separate topic. Refer to [Factory Process in Production](#factory-process-in-production) and [Identity Management](#identity-management).

| Block | What it is | Where |
|---|---|---|
| Server CA | Signs the server certificates of the platform's TLS and mTLS endpoints. It signs no vehicle identities. Refer to [Remote and Local PKI](#remote-and-local-pki) | [`iac/terraform/pki.tf`](../iac/terraform/pki.tf) |
| Secret Manager | Stores service secrets. The External Secrets Operator syncs them into the cluster | [`iac/terraform/secrets.tf`](../iac/terraform/secrets.tf) |
| IAM & workload identity | Service accounts scoped per workload | [`iac/terraform/iam.tf`](../iac/terraform/iam.tf) |
| Network boundary | VPC and private GKE nodes | [`iac/terraform/network.tf`](../iac/terraform/network.tf) |

The NATS client port (4222) does not use TLS yet. Only the leaf port (7422), which the vehicles use, has TLS. A planned security upgrade of Nexus SDV changes this soon.

## Reference

The platform inventory, with the NATS identities, the GCP service accounts and the databases, is in [Operations](OPERATIONS.md#platform-inventory).

### Building blocks

| Zone | Building block | Purpose | Code |
|---|---|---|---|
| Factory | Factory CA | Signs the factory certificates of the prototype factory solution | [`pki.tf`](../iac/terraform/pki.tf), [local script](../iac/operating/clients/generate-factory-cert.sh) |
| | Factory helper | Issues factory certificates with remote PKI | [`factory-helper/`](../cloud/factory-helper/) |
| Vehicle | Test clients | Register and publish simulated telemetry | [Python](../iac/operating/clients/python/), [Go](../iac/operating/clients/vehicle-client/) |
| | Certificates and keys | Factory certificate, issued by the factory. Operational certificate, issued by Nexus. Both with their private key | [Python SDK](../iac/operating/clients/python/nexus_sdk/), [Go client](../iac/operating/clients/vehicle-client/) |
| Nexus Cloud Platform | Artifact Registry | Stores the container images | [`registry.tf`](../iac/terraform/registry.tf) |
| | Bigtable | Stores telemetry by vehicle and timestamp | [`bigtable.tf`](../iac/terraform/bigtable.tf) |
| | Cloud DNS zone and external-dns | Publish the host names of the platform endpoints. Remote PKI only | [`dns.tf`](../iac/terraform/dns.tf), [`helm/external-dns/`](../iac/helm/external-dns/) |
| | Cloud SQL | Hosts the relational [databases](OPERATIONS.md#databases) | [`sql.tf`](../iac/terraform/sql.tf) |
| | FleetView | Default web client: overview of the registered vehicles and their telemetry | [`data-web-client/`](../cloud/fleet-ui/) |
| | Keycloak | Issues access tokens and authenticates users | [`helm/keycloak/`](../iac/helm/keycloak/) |
| | NATS auth-callout | Verifies tokens and assigns connection permissions | [`auth-callout/`](../cloud/auth-callout/) |
| | NATS hub | Routes messages between clients and services | [`helm/nats/`](../iac/helm/nats/) |
| | NATS-Bigtable connector | Writes telemetry to Bigtable | [`helm/nats-bigtable-connector/`](../iac/helm/nats-bigtable-connector/) |
| | Registration CA | Signs the operational certificates | [`secrets.sh`](../iac/bootstrapping/lib/secrets.sh), [`pki.tf`](../iac/terraform/pki.tf) |
| | Registration server | Issues operational certificates and reports VINs | [`registration/`](../cloud/registration/) |
| | Server CA | Signs the server certificates of the platform endpoints | [`pki.tf`](../iac/terraform/pki.tf) |
| | VIN registry | Records enrolled vehicles | [`vin-registry/`](../cloud/vin-registry/) |

With local PKI, the CAs are OpenSSL CAs. With remote PKI, they are CA Service pools. Refer to [Remote and Local PKI](#remote-and-local-pki).

### NATS subjects

| Subject | Direction | Content |
|---|---|---|
| `telemetry.<vin>` | vehicle → hub | Nexus `TelemetryMessage` from the test clients |
| `telemetry-generic.<vin>` | vehicle → hub | A `MetricsReport` in the Android SDV Telemetry Service format from the Go client |
| `telemetry-aaos-sdv.<vin>` | vehicle → hub | A `MetricsReport` from an AAOS vehicle, with the report type `com.android.sdv.telemetry.VehicleTelemetryData` |

Release 1.2.2 uses three forms of subject. A planned change brings them into one scheme in which the subject names the message format and the vehicle. A planned security upgrade of Nexus SDV restricts each vehicle to its own subjects and adds the subjects for further directions of communication.

### Interface definitions

The telemetry schemas in [`proto/`](../proto/) define the following wire formats:

| File | Package | Use |
|---|---|---|
| [`telemetry.proto`](../proto/telemetry.proto) | `telemetry` | `TelemetryMessage` on `telemetry.<vin>`, the Nexus format |
| [`metrics_report.proto`](../proto/metrics_report.proto) | `google.sdv.telemetry` | `MetricsReport` on `telemetry-generic.<vin>` and `telemetry-aaos-sdv.<vin>`, the format of the Android SDV Telemetry Service |
| [`vehicle_telemetry.proto`](../proto/vehicle_telemetry.proto) | `com.android.sdv.telemetry` | `VehicleTelemetryData`, the signals inside `report_data` of a `MetricsReport` from the Go client |

### Glossary

| Term | Meaning |
|---|---|
| AAOS | Android Automotive OS, the in-vehicle operating system Nexus targets |
| CA | Certificate authority |
| CSR | Certificate signing request |
| GKE | Google Kubernetes Engine, which runs the platform services |
| JWT | JSON Web Token: the format of the Keycloak access token and of the NATS user JWT |
| Keycloak | Open-source identity and access management server that issues the platform's OAuth 2.0 access tokens ([keycloak.org](https://www.keycloak.org/)) |
| Leaf node | A NATS server on the vehicle that connects to the hub with the operational certificate ([NATS leaf nodes](https://docs.nats.io/running-a-nats-service/configuration/leafnodes)) |
| mTLS | Mutual TLS: client and server both authenticate with a certificate |
| NATS | Open-source messaging system that carries the platform's messages ([nats.io](https://nats.io/)) |
| PKI | Public key infrastructure: the CAs and the certificates they issue |
| SDV | Software-defined vehicle |
| VIN | Vehicle identification number |
| Wombat | Stream processor that runs the NATS-Bigtable connector |
