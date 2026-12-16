# Security Policy

This policy describes how vulnerabilities in Nexus SDV are reported and handled, which versions receive security fixes, and what must be secured when the reference platform is deployed into a Google Cloud project.

## Contents

- [Reporting a Vulnerability](#reporting-a-vulnerability)
- [Supported Versions](#supported-versions)
- [Scope](#scope)
  - [In scope](#in-scope)
  - [Out of scope](#out-of-scope)
- [Security Model](#security-model)
- [Reference Deployment Defaults](#reference-deployment-defaults)
- [Operator Responsibilities](#operator-responsibilities)
  - [Project access](#project-access)
  - [Generated credentials](#generated-credentials)
  - [Bootstrap machine](#bootstrap-machine)
  - [Factory identity](#factory-identity)
- [Security Practices in This Repository](#security-practices-in-this-repository)
- [Disclosure Policy](#disclosure-policy)

## Reporting a Vulnerability

To report a security issue, please use [g.co/vulnz](https://g.co/vulnz).


We use g.co/vulnz for our intake, and do coordination and disclosure here using GitHub Security Advisory to privately discuss and fix the issue.

Vulnerabilities must not be reported through public GitHub issues, pull requests or discussions.

A report can be assessed faster when it contains:

- The affected component and the release, tag or commit that was tested.
- The deployment variant, where the issue depends on it: local or remote PKI, and any setting changed from the reference configuration.
- Steps to reproduce the issue, or a proof of concept.
- The impact: what an attacker gains, and which access or network position is required first.

Credentials, VINs, telemetry and personal data from a production system must not be included in a report. Test data or redacted values should be used instead.

## Supported Versions

Security fixes are released as patch versions of the latest release line. Earlier release lines do not receive fixes, so an affected installation must be upgraded to obtain them.

| Version | Supported |
|---|---|
| 1.2.x | Yes |
| < 1.2 | No |

The release history is recorded in the [changelog](docs/changelog.md).

## Scope

### In scope

All code and configuration maintained in this repository:

| Area | Location |
|---|---|
| Platform services | [`cloud/`](cloud/) |
| Infrastructure as code and operating tools: Terraform, Helm charts, Cloud Build pipelines, bootstrap and operating scripts | [`iac/`](iac/) |
| Message schemas | [`proto/`](proto/) |
| Samples and test clients | [`samples/`](samples/), [`iac/operating/clients/`](iac/operating/clients/) |
| Agent skills | [`.agents/plugins/nexus-sdv/skills/`](.agents/plugins/nexus-sdv/skills/) |

### Out of scope

- Vulnerabilities in third-party software that the platform deploys or depends on, such as Keycloak, NATS, Wombat, the External Secrets Operator or Google Cloud services. These should be reported to the respective project or vendor. A report is in scope when the way Nexus SDV configures, pins or exposes such a component creates the vulnerability.
- Behavior described under [Reference Deployment Defaults](#reference-deployment-defaults), unless the report demonstrates a way around the control described there.
- Attacks that require prior administrative access to the Google Cloud project or to the GKE cluster.
- Deployments whose configuration differs from the reference configuration in this repository, and forks of the repository.

## Security Model

Every vehicle connection is authenticated with credentials derived from a chain of certificates. Nothing about a vehicle is configured into the messaging layer in advance. Each connection is evaluated on the identity it presents.

| Step | Credential | Issued by | Default lifetime |
|---|---|---|---|
| Factory | Factory certificate | Factory CA | 730 days from the factory helper, 365 days from the local script |
| Registration | Operational certificate, carrying the VIN | Registration server, signed by the registration CA | 90 days |
| Authentication | Access token | Keycloak | 12 hours |
| Authorization | NATS user JWT for one connection | auth-callout | One hour |

A vehicle presents its factory certificate over mutual TLS (mTLS) to the registration server, which signs the vehicle's certificate signing request and returns an operational certificate. The vehicle then authenticates to Keycloak over mTLS with the operational certificate and receives an access token, which it presents to the NATS hub. The hub delegates every connection to auth-callout, which verifies the token and issues a NATS user JWT for that connection. A connection reaches the hub only with a valid access token, which a vehicle obtains with its operational certificate. In release 1.2.2, the connection is not yet restricted to the subjects of its own vehicle: auth-callout derives the permissions from the realm roles in the token, and the vehicle client `car` carries no role that grants subjects. A planned security upgrade of Nexus SDV restricts each connection to its own vehicle.

The cloud side is protected by the following controls:

| Control | Implementation |
|---|---|
| Workload identity | Each platform workload runs under its own Google service account. |
| Secret storage | Service secrets are held in Secret Manager. Cloud Build reads them during deployment, and the External Secrets Operator synchronizes those of FleetView and the NATS-Bigtable connector into the cluster. See [Secrets](docs/OPERATIONS.md#secrets). |
| Network boundary | GKE nodes are private within the platform's VPC. |
| Data access | FleetView signs users in through Keycloak. |

The complete reference is in [Identity Management](docs/ARCHITECTURE.md#identity-management), [Remote and Local PKI](docs/ARCHITECTURE.md#remote-and-local-pki) and [Platform security](docs/ARCHITECTURE.md#platform-security) of the architecture document, and in [NATS accounts and identities](docs/OPERATIONS.md#nats-accounts-and-identities) and [GCP service accounts](docs/OPERATIONS.md#gcp-service-accounts) of the operations guide.

## Reference Deployment Defaults

Nexus SDV is a reference implementation. Its defaults are chosen so that a complete platform can be installed quickly within a single Google Cloud project, and several of them trade hardening for that simplicity. Each such default is listed below, together with the setting or practice that addresses it.

These defaults are documented behavior and are not treated as vulnerabilities when reported as such. A report is in scope when it demonstrates a way to bypass one of the controls described here, or a consequence of a default that this section does not state.

Each default should be reviewed against the security requirements of the target environment before the platform carries production traffic.

| Area | Default | Recommendation |
|---|---|---|
| NATS client port | Port 4222 accepts connections without TLS. Access tokens and telemetry sent through it travel in plaintext. | Treat the port as an unencrypted transport. Production traffic requires transport encryption. A planned security upgrade changes this. |
| Vehicle permissions on NATS | A connection needs a valid access token. Within the platform's account, NATS does not yet restrict it to the subjects of its own vehicle. | Treat every holder of a valid access token from the platform's Keycloak as trusted for all telemetry. A planned security upgrade restricts each connection to its own vehicle. |
| PKI strategy | Local PKI is the default. The bootstrap generates self-signed certificate authorities, stores their private keys in Secret Manager, and clients reach platform services by IP address. | Use remote PKI, which issues service certificates from Certificate Authority Service and publishes service hostnames in Cloud DNS. |
| Service certificates (remote PKI) | Certificates are valid for 30 days and are not renewed automatically. | Monitor expiry with [`nexus-cert-status.sh`](iac/operating/nexus-cert-status.sh) or the platform health check. Both warn 7 days ahead. See [Certificate management](docs/OPERATIONS.md#certificate-management). |
| Vehicle certificates | Nothing renews an operational certificate while a client is running. The sample clients check theirs at startup. | Long-running clients must re-register before their operational certificate expires. |
| Internet-facing services | Keycloak, the NATS hub, the registration server, FleetView and, with remote PKI, the factory helper are exposed through Google Cloud load balancers. | Restrict access to these endpoints to the networks that vehicles and operators use. |
| Public trust anchors | The platform's CA certificates are published in the public, read-only bucket `<PROJECT_ID>-nexus-sdv-public`. | No action required. The bucket holds certificates only, no private keys, so that clients can verify the platform without a Google Cloud credential. |
| Certificate revocation | A certificate cannot be revoked before it expires: the CA pools use the DevOps tier of Certificate Authority Service, and the registration server publishes no revocation list. | Keep the certificate lifetimes short. They are set in `.bootstrap_env`. Revocation is a planned change. See [Open points](docs/ARCHITECTURE.md#open-points). |
| Log level | auth-callout and Keycloak log at `DEBUG`. | Set `LOG_LEVEL` of auth-callout and `logLevel` of Keycloak to `INFO`. See [Logs](docs/OPERATIONS.md#logs). |
| Container images | Four images of the builds are not pinned to a version. | Pinning is planned. See [Components and images](docs/OPERATIONS.md#components-and-images). |

## Operator Responsibilities

The platform is deployed into, and runs entirely within, the operator's own Google Cloud project. Securing that project, and the material the bootstrap creates in it, is therefore the operator's responsibility. The areas below require particular attention, in addition to the [Reference Deployment Defaults](#reference-deployment-defaults).

### Project access

IAM roles in the platform project determine who can administer the platform. Secret Manager requires the closest control: it holds the registration CA key and, with local PKI, the keys of all three certificate authorities. Read access to Secret Manager is therefore equivalent to the ability to issue vehicle identities, and should be granted only to the operators and workloads that need it.

### Generated credentials

The bootstrap generates the following credentials and stores them in Secret Manager:

| Secret | Purpose |
|---|---|
| `KEYCLOAK_ADMIN_PASSWORD` | Administrator access to Keycloak |
| `FACTORY_OPERATOR_CLIENT_SECRET` | Client secret of the `factory-operator` Keycloak client |
| `NEXUS_FLEET_INITIAL_PASSWORD` | Initial password of the `nexus-fleet` FleetView user. It is single-use, and Keycloak requires a new password at first sign-in. |

All other secrets are listed in [Secrets](docs/OPERATIONS.md#secrets). The Keycloak provisioning scripts print client secrets and passwords to standard output. That output must be kept out of shared logs, tickets and chat. See [Identity and access management](docs/OPERATIONS.md#identity-and-access-management).

### Bootstrap machine

The machine that runs the bootstrap holds files that require the same protection as Secret Manager:

| File | Content | Handling |
|---|---|---|
| `iac/bootstrapping/.bootstrap_env` | Environment configuration of the platform | Excluded by `.gitignore` |
| `cloud/registration/pki/` | Certificate authority files, including their private keys | Excluded by `.gitignore` |
| `iac/operating/nexus-policy.local.sh` | Names of real projects protected from cleanup | Must not be published. See [Resource protection policy](docs/OPERATIONS.md#resource-protection-policy). |

### Factory identity

The factory CA is the root of every vehicle identity, so the way it is operated should be decided before production vehicles are enrolled.

| PKI strategy | Factory CA |
|---|---|
| Local PKI (default) | Generated by the bootstrap. Its key is kept in Secret Manager next to the platform's own certificate authorities. |
| Remote PKI | Factory certificates are issued by the factory helper from a Certificate Authority Service pool. |

See [Factory](docs/ARCHITECTURE.md#factory).

## Security Practices in This Repository

| Practice | Description |
|---|---|
| Code review | Every change, including changes from project members, is reviewed through a GitHub pull request. Contributors sign the Google Contributor License Agreement. See [How to Contribute](CONTRIBUTING.md). |
| Code ownership | Reviewers are assigned in [`CODEOWNERS`](.github/CODEOWNERS) when the maintainers are named. |
| Dependency updates | Updates for vulnerable dependencies are proposed by Dependabot as pull requests. |
| License scanning | A [Trivy license scan](.github/workflows/trivy-license-scan.yml) runs on every pull request to `main` and fails on high or critical findings. |
| Credential handling | Platform credentials are not stored in the repository. They are generated by the bootstrap into Secret Manager, and the Helm values and the Keycloak realm file carry placeholders that the deployment replaces. |

## Disclosure Policy

The fix for a reported vulnerability is coordinated privately in a GitHub Security Advisory. Once a release containing the fix is available, the advisory is published and the fix is listed in the [changelog](docs/changelog.md).

Nexus SDV is not an officially supported Google product and is not eligible for the [Google Open Source Software Vulnerability Rewards Program](https://bughunters.google.com/open-source-security).
