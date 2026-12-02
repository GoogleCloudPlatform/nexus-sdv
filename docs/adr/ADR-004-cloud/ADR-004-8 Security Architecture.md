# ADR-004-8: Define the security architecture as layered zones with one identity for each actor at each boundary

| Field        | Value                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| :----------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **Status**   | Proposed                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| **Date**     | 2026-11-16                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| **Deciders** | To be named                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| **Related**  | [ADR-004-1](ADR-004-1-IAP%20Proxy%20for%20Non-vehicle%20access.md), [ADR-004-2](ADR-004-2%20ClusterIP%20isolation%20for%20internal%20cloud%20services.md), [ADR-004-3](ADR-004-3%20B2B%20access%20via%20Internal%20Load%20Balancer%20and%20Service%20Account%20IAM.md), [ADR-004-4](ADR-004-4%20Vehicle%20M2M%20access%20via%20mTLS%20endpoints.md), [ADR-004-5](ADR-004-5%20Boundaries%20of%20Control%20&%20Data%20Plane%20Components.md), [ADR-004-6](ADR-004-6%20Fleet-UI%20placement%20and%20data%20streaming.md), [ADR-004-7](ADR-004-7%20Bigtable%20use%20by%20Fleet-UI%20and%20downstream%20analytics.md), [ADR-004-9](ADR-004-9%20mTLS%20between%20Nexus%20SDV%20services.md) |

## Context and Problem Statement

The security controls of the Nexus SDV backend are in different records: ADR-004-1 to ADR-004-7 and ADR-004-9. No record shows them as one design.

Today the backend has three groups of clients: vehicles, platform operators and factory tools. New actors come in a subsequent stage: vehicle owners, external B2B systems and partner backends. The Nexus
Bridge adds RPC subjects for vehicles (ADR-004-4).

This means that a reader cannot see which zones the platform has, which identity each actor uses and which control is at each boundary. It also means that a control that is only a plan can look like a control that is built.

The architecture today, with no zones:

```mermaid
flowchart LR
    V["Vehicle"] -->|mTLS, certificate optional at two endpoints| PUB["Five public LoadBalancer Services"]
    OP["Platform operator"] -->|login in the application| PUB
    NET["Internet"] -.->|no check at the edge| PUB
    PUB --> C["Cluster: no NetworkPolicy,<br/>plaintext between services"]
    C --> D[("Data stores<br/>Cloud SQL with a public IP address")]
```

## Decision Drivers

1. Each actor must have one identity at each boundary, and one place must check it.
2. Nothing must be public unless a record names it.
3. A control that is only a plan must show as a plan.

## Decision Outcome

Chosen option: **Layered zones with one identity for each actor at each boundary**. Each boundary then
has one owner and one check, and the records follow this shape.

| Zone                         | Contains                                                                     | Boundary control                                                                                                                                                     |
| ---------------------------- | ---------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Vehicle                      | AAOS SDV, Nexus Bridge, nexus-connectivity-agent, NATS leaf                  | mTLS with the operational certificate (ADR-004-4)                                                                                                                    |
| Edge for persons and systems | L7 load balancer                                                             | IAP, one backend service for each path. A client certificate on path 4 for factory tools. HTTPS to the backends, with a check of the backend certificate (ADR-004-1) |
| Edge for vehicles            | Passthrough load balancers: registration, Keycloak, NATS 7422                | TLS ends in the service (ADR-004-4)                                                                                                                                  |
| Cluster                      | All services on `ClusterIP`. The vehicle endpoints are the only public ports | Default-deny NetworkPolicy (ADR-004-2)                                                                                                                               |
| Partner link                 | Internal load balancer over a private connection                             | Service account IAM. HTTPS to the service, with a check of its certificate (ADR-004-3)                                                                               |
| Data stores                  | Bigtable, BigQuery, Cloud SQL, CA Service, Secret Manager                    | Workload Identity, IAM, no public IP address (ADR-004-2, ADR-004-7)                                                                                                  |

| Actor                                      | Boundary                             | Identity                                                                                                                                                           | Checked by                                     |
| ------------------------------------------ | ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------- |
| Vehicle                                    | Edge for vehicles, registration 8443 | Factory certificate                                                                                                                                                | registration                                   |
| Vehicle                                    | Edge for vehicles, Keycloak 8443     | Operational certificate with the VIN in the CN                                                                                                                     | Keycloak                                       |
| Vehicle                                    | Edge for vehicles, NATS 7422         | Operational certificate in the TLS handshake                                                                                                                       | NATS hub                                       |
| Vehicle                                    | NATS hub                             | The VIN from the operational certificate, and the roles from the Keycloak token (ADR-004-4)                                                                        | auth-callout                                   |
| Factory tool                               | Edge for persons and systems, path 4 | Client certificate of the factory tool (ADR-004-1)                                                                                                                 | L7 load balancer                               |
| Factory tool                               | factory-helper                       | Keycloak token with the role `factory-operator`. Only factory-helper uses this role                                                                                | factory-helper                                 |
| Platform operator                          | Edge for persons and systems         | Google identity (IAP)                                                                                                                                              | L7 load balancer                               |
| Platform operator                          | FleetView                            | Keycloak login                                                                                                                                                     | FleetView                                      |
| Platform operator                          | Keycloak admin console               | Keycloak login of an administrator (ADR-004-1)                                                                                                                     | Keycloak                                       |
| Vehicle owner                              | Edge for persons and systems         | Google identity (IAP). Assumption, to test (ADR-004-1)                                                                                                             | L7 load balancer                               |
| External B2B system (internet)             | Edge for persons and systems         | Google identity (IAP) on path 3. Assumption, to test (ADR-004-1)                                                                                                   | L7 load balancer                               |
| Partner backend (private link)             | Partner link                         | Service account. The place of the check is an assumption to test (ADR-004-3)                                                                                       | Internal load balancer or the platform service |
| Cloud service                              | NATS hub                             | Keycloak token of a client with a role for cloud services. Permissions from the grants in the registry (ADR-004-4). A service certificate on port 4222 (ADR-004-9) | auth-callout                                   |
| Platform component                         | NATS hub                             | Fixed NATS user, one for each component (ADR-004-4). A service certificate on port 4222 (ADR-004-9)                                                                | NATS hub                                       |
| Service of Nexus SDV                       | vin-registry                         | Service certificate, mutual TLS (ADR-004-2, ADR-004-9)                                                                                                             | vin-registry                                   |
| Service of Nexus SDV                       | nexus-registry                       | Service certificate, mutual TLS (ADR-004-2, ADR-004-9)                                                                                                             | nexus-registry                                 |
| Cloud service                              | nexus-registry                       | Service certificate and Keycloak token (ADR-004-2)                                                                                                                 | nexus-registry                                 |
| Reader of telemetry (FleetView, analytics) | BigQuery                             | Google service account with IAM on the dataset (ADR-004-7)                                                                                                         | BigQuery                                       |
| Client of data-api (tests, samples)        | data-api                             | Keycloak token with the role of that client (ADR-004-7)                                                                                                            | data-api                                       |

Security deliverables that follow, each with the record that it belongs to:

| No. | Deliverable                                                                                         | Record            |
| --- | --------------------------------------------------------------------------------------------------- | ----------------- |
| 1   | Private `ClusterIP` for all internal services                                                       | ADR-004-2, rule 7 |
| 2   | L7 load balancer with four scoped paths, three of them with IAP                                     | ADR-004-1         |
| 3   | Integrations between backends through an internal load balancer                                     | ADR-004-3         |
| 4   | NATS permissions for the Bridge pub/sub and RPC subjects, and the identity rules for cloud services | ADR-004-4         |
| 5   | End-to-end vehicle registration                                                                     | ADR-004-5         |
| 6   | A review of the code with Google CodeMender                                                         | This record       |
| 7   | TLS between services, mutual at the NATS hub and the two registries                                 | ADR-004-9         |

Assumption, to check for deliverable 6: the availability of CodeMender, its scope and the
form of its findings. Its fixes arrive as changes for review. No fix is merged until a
person has read it.

The platform has five trust anchors. With remote PKI, each is its own CA pool in CA
Service (`iac/terraform/pki.tf:5-10`). No pool signs for a second purpose:

| CA                   | Signs                                           | Trusted by                                                                   | Record                       |
| -------------------- | ----------------------------------------------- | ---------------------------------------------------------------------------- | ---------------------------- |
| Server CA            | The server certificates of the public endpoints | Vehicles and other clients                                                   | `iac/terraform/pki.tf:15-33` |
| Factory CA           | The factory certificate of a vehicle            | registration                                                                 | ADR-004-4                    |
| Registration CA      | The operational certificate of a vehicle        | Keycloak 8443, NATS 7422                                                     | ADR-004-4                    |
| Service CA           | The certificate of each workload in the cluster | The services, NATS 4222, the L7 load balancer and the internal load balancer | ADR-004-9                    |
| CA for factory tools | The client certificate of a factory tool        | L7 load balancer, path 4                                                     | ADR-004-1                    |

Each row of the actor table is one boundary. An actor that passes two boundaries has one
identity at each of them: the platform operator has a Google identity at the edge and a
Keycloak login in FleetView.

The vehicle shows two credentials at the NATS hub. The two together are its one identity
there: the certificate gives the VIN, and the token gives the roles (ADR-004-4). A cloud
service and a platform component also show two: the service certificate, and the token or
the NATS user.

TLS between services is not part of this record. ADR-004-9 decides it.

The detail of each control stays in the linked records. The security of the vehicle
software itself (AAOS) is not part of this record.

## Considered Options

### 1. Layered zones, one identity for each actor at each boundary (Chosen)

```mermaid
flowchart LR
    subgraph vz["Vehicle zone"]
        V["AAOS SDV, Nexus Bridge,<br/>nexus-connectivity-agent, NATS leaf"]
    end
    P["Platform operator, vehicle owner,<br/>external B2B system"]
    FT["Factory tool"]
    PB["Partner backend<br/>service account"]
    subgraph ev["Edge for vehicles"]
        NLB["Passthrough load balancers:<br/>registration, Keycloak, NATS 7422"]
    end
    subgraph ep["Edge for persons and systems"]
        ALB["L7 load balancer<br/>IAP on paths 1 to 3, client certificate on path 4"]
    end
    subgraph pl["Partner link"]
        IL["Internal load balancer<br/>Private Service Connect"]
    end
    subgraph cz["Cluster: ClusterIP, default-deny NetworkPolicy"]
        CP["Control plane:<br/>registration, factory-helper, Keycloak,<br/>auth-callout, registries"]
        DP["Data plane:<br/>NATS hub, connector,<br/>nexus-pubsub-consumer, FleetView<br/>Test option: data-api"]
    end
    subgraph dz["Data stores: Workload Identity, no public IP address"]
        D[("Bigtable, Cloud SQL,<br/>CA Service, Secret Manager")]
    end
    V -->|mTLS, operational certificate| NLB
    P -->|HTTPS, Google identity| ALB
    FT -->|mTLS, path 4| ALB
    PB -->|service account IAM| IL
    NLB --> CP
    NLB --> DP
    ALB --> DP
    ALB --> CP
    IL --> DP
    CP --> D
    DP --> D
```

**Pros**

- One check at each boundary, and each check has a record.

**Cons**

- NetworkPolicy does not know the identity of a workload. The service certificates of ADR-004-9 give it, and cert-manager is a component that a team must operate.

### 2. Service mesh with workload identity

A mesh gives mTLS and identity between all services.

**Pros**

- Identity between services without code changes.

**Cons**

- A service mesh adds additional complexity for few GKE services.
- A team must run the mesh for the whole platform.

## Consequences

- **Positive:**
  - One view of the zones, the actors and the checks.
  - A new service adds a row.
- **Risks and Mitigations:**
  - **Risk:** Gaps in code that this record does not close. Known today:
    - `CLIENT_ENFORCEMENT` is `log` in auth-callout.
    - vin-registry and nexus-registry have no authentication.
    - The Keycloak keys are fixed in auth-callout.
    - factory-helper mode 2 returns a private key.
    - FleetView does not do the TLS check for Keycloak.

    **Mitigation:** Each gap is a line in the record that owns it (ADR-004-5).
    ADR-004-6 and ADR-004-9 own the TLS check of FleetView.
  - **Risk:** An automated fix introduces a fault.
    **Mitigation:** Review and the tests of the service run before a merge.
  - **Risk:** Vehicle owners or B2B systems have no Google identity.
    **Mitigation:** Test it before paths 2 and 3 of ADR-004-1 are built.

## References

- [Identity-Aware Proxy](https://cloud.google.com/iap/docs/concepts-overview)
- [GKE network policy](https://cloud.google.com/kubernetes-engine/docs/how-to/network-policy)
- [Private Service Connect](https://cloud.google.com/vpc/docs/private-service-connect)
- [NATS, TLS](https://docs.nats.io/running-a-nats-service/configuration/securing_nats/tls)
