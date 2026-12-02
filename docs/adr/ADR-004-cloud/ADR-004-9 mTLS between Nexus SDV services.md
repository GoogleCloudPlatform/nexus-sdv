# ADR-004-9: Protect the communication between Nexus SDV services with mTLS

| Field        | Value                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| :----------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **Status**   | Proposed. A test of the mesh options (Linkerd, and the managed Istio of Google in ambient mode) can change the chosen option.                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| **Date**     | 2026-11-16                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| **Deciders** | To be named                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| **Related**  | [ADR-004-1](ADR-004-1-IAP%20Proxy%20for%20Non-vehicle%20access.md), [ADR-004-2](ADR-004-2%20ClusterIP%20isolation%20for%20internal%20cloud%20services.md), [ADR-004-3](ADR-004-3%20B2B%20access%20via%20Internal%20Load%20Balancer%20and%20Service%20Account%20IAM.md), [ADR-004-4](ADR-004-4%20Vehicle%20M2M%20access%20via%20mTLS%20endpoints.md), [ADR-004-5](ADR-004-5%20Boundaries%20of%20Control%20&%20Data%20Plane%20Components.md), [ADR-004-7](ADR-004-7%20Bigtable%20use%20by%20Fleet-UI%20and%20downstream%20analytics.md), [ADR-004-8](ADR-004-8%20Security%20Architecture.md)) |

## Context and Problem Statement

The services of Nexus SDV run in one GKE Autopilot cluster. ADR-004-2 puts them on private `ClusterIP` Services and adds a default-deny NetworkPolicy. It does not decide TLS between services. This record decides the approach.

Today the traffic between services is plaintext:

- NATS port 4222 has no TLS. Only the leaf link on 7422 has TLS. The platform components (ADR-004-4)
  connect on 4222.
- vin-registry and nexus-registry serve HTTP on port 8080.
- FleetView does not do the TLS check for Keycloak: `NODE_TLS_REJECT_UNAUTHORIZED=0`.

The architecture today:

```mermaid
flowchart LR
    REG["registration"] -->|HTTP, plaintext| VR["vin-registry"]
    FH["factory-helper"] -->|HTTP, plaintext| VR
    FV["FleetView"] -->|HTTP, plaintext| VR
    CS["Cloud service"] -->|HTTP, plaintext| NR["nexus-registry"]
    C["nats-bigtable-connector"] -->|4222, no TLS| HUB["NATS hub"]
    NR -->|4222, no TLS| HUB
    CO["auth-callout"] -->|4222, no TLS| HUB
```


This setup means that a pod in the cluster that an attacker controls can read the traffic if it gets to the network path. It also means that a service cannot prove to another service which workload it is. NetworkPolicy limits which pod connects, but it does not encrypt and it does not know the identity of a workload.

## Decision Drivers

1. Encryption must protect the traffic between services.
2. A service must know the identity of the workload that calls it.
3. The solution must include NATS, because the hub carries most traffic of the platform.
4. The solution must operate on GKE Autopilot.
5. The effort to operate the solution must be small.
6. The trust anchor for services must not be a trust anchor for vehicles.

## Decision Outcome

Chosen option: **TLS in the applications, with certificates from cert-manager**. It is the only option that is known to include NATS, because NATS has TLS in its own protocol. It adds no proxy between the services, so the constraints of the May 2026 test do not apply.

| Part                   | Decision                                                                                                                                                                                                                                              |
| ---------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Certificate authority  | An additional CA pool in CA Service for services only. (ADR-004-8)                                                                                                                                                                                    |
| Issuance               | cert-manager issues one certificate for each workload and renews it                                                                                                                                                                                   |
| NATS hub               | TLS on port 4222 with `verify: true`. Each platform component and each cloud service connects with its own certificate (ADR-004-4)                                                                                                                    |
| HTTP and gRPC services | Each server has a server certificate. Mutual TLS where the caller must prove its identity: each caller of vin-registry and nexus-registry, also a cloud service (ADR-004-2, rule 6)                                                                   |
| Clients                | Each client trusts the service CA through a CA bundle. Each client does the TLS check. The L7 load balancer and the internal load balancer are clients too: they do a check of each backend certificate against the service CA (ADR-004-1, ADR-004-3) |
| Order                  | NATS 4222 first, then vin-registry and nexus-registry, then the other services.                                                                                                                                                                       |

TLS is mutual at the NATS hub and at the two registries. On the other connections the server shows a certificate, and the client checks it. Thus driver 2 applies at these three places only. A different service that must know its caller gets mutual TLS in the same way.

mTLS gives the identity of the workload. The authorization stays in the applications: Keycloak tokens and NATS permissions (ADR-004-4).

Keycloak is one of the servers. It gets a server certificate from the service CA for the calls from the cluster. NATS, Keycloak and registration then hold certificates from two CAs: one from the server CA for their public vehicle port, and one from the service CA for the traffic in the cluster (ADR-004-8).

Option 2 (Linkerd) is the alternative. It gives mTLS without code changes, and it has its own proxy, not the proxy of the May 2026 test. Two facts are not known: if it operates on GKE Autopilot, and if it carries the NATS traffic. A test in a test environment answers the two questions. If the answers are yes, a new record can replace this one.

Option 3, the managed Istio of Google in ambient mode, is the second candidate for the test. First find if it is available on GKE Autopilot.

## Considered Options

### 1. TLS in the applications, with certificates from cert-manager (Chosen)

Each service ends TLS in its own process. cert-manager gets the certificates from CA Service through the Google CAS issuer and writes them to Kubernetes Secrets.

```mermaid
flowchart LR
    CAS["CA Service<br/>CA pool for services"] --> CM["cert-manager"]
    CM -->|certificate for each workload| S1["registration, factory-helper"]
    CM --> S2["vin-registry, nexus-registry"]
    CM --> S3["NATS hub"]
    CM --> S4["connector, auth-callout, FleetView,<br/>nexus-pubsub-consumer"]
    S1 -->|mTLS| S2
    S4 -->|TLS 4222, verify| S3
    S2 -->|TLS 4222, verify| S3
    S4 -->|mTLS, FleetView| S2
    CM --> S6["Cloud services"]
    CM --> S7["Keycloak"]
    S6 -->|TLS 4222, verify| S3
```

**Pros**

- It includes NATS. The hub has the pattern today on port 7422.
- No proxy and no mesh control plane to operate.
- registration has a certificate reload in its code today.
- The platform uses CA Service today.

**Cons**

- Each service gets a code change or a configuration change.
- Each service must reload its certificate after a renewal.
- The services give no traffic metrics. Each service must give its own.
- A new service has no mTLS until its owner adds it.

### 2. Linkerd

Linkerd adds its own small proxy to each pod. It gives mTLS between meshed pods automatically. For a protocol where the server sends the first bytes, the port is marked as opaque, and Linkerd carries it as TCP with mTLS.

```mermaid
flowchart LR
    subgraph a["Pod A"]
        SA["Service A"] --> PA["Linkerd proxy"]
    end
    subgraph b["Pod B"]
        PB["Linkerd proxy"] --> SB["Service B"]
    end
    PA -->|mTLS, automatic| PB
    CP["Linkerd control plane<br/>identity, destination"] -.-> PA
    CP -.-> PB
```

**Pros**

- mTLS and workload identity without code changes.
- Traffic metrics from the proxy.
- An opaque port can carry NATS. Assumption, to test.

**Cons**

- A mesh to operate and to update. For the small number of services this is overkill.
- Linkerd on GKE Autopilot is an assumption to test. The proxy setup uses network permissions that Autopilot limits.

### 3. Cloud Service Mesh, the managed Istio of Google, with sidecars

Google operates the control plane. Each pod gets a sidecar proxy.

```mermaid
flowchart LR
    subgraph a["Pod A"]
        SA["Service A"] --> EA["Sidecar proxy"]
    end
    subgraph b["Pod B"]
        EB["Sidecar proxy"] --> SB["Service B"]
    end
    EA -->|mTLS| EB
    HUB["NATS hub<br/>outside the mesh, no mTLS"]
    SA -.->|plaintext| HUB
```

**Pros**

- Google operates the control plane, and Autopilot has support for it.
- mTLS, workload identity and traffic metrics without code changes.
- It worked for Keycloak in a May 2026 test.

**Cons**

- NATS got no mTLS in the May 2026 test, because it could not pass the sidecar proxy.
- The health check on port 7877 marked NATS unhealthy in the same test.
- NATS carries most traffic of the platform, so the mesh protects the smaller part.
- For the small number of services a mesh is overkill

### 4. Cloud Service Mesh in ambient mode

Ambient mode has no sidecar. A proxy on each node carries the traffic as TCP with mTLS. It does not use the protocol detection of the sidecar proxy for this layer.

**Pros**

- No sidecar in the pods.
- NATS can possibly pass, because the node proxy does not wait for the client. Assumption,
  to test.

**Cons**

- The availability of ambient mode in the managed product on Autopilot is an assumption to
  check.
- A node proxy uses node permissions that Autopilot limits. Assumption, to check.
- For the small number of services a mesh is overkill

### 5. No TLS between services

NetworkPolicy from ADR-004-2 is the only control.

**Pros**

- No work.

**Cons**

- No encryption and no workload identity.
- A missing NetworkPolicy rule is the only thing between an attacker and the traffic.

## Consequences

- **Positive:**
  - The traffic between services is encrypted, for NATS too.
  - The NATS hub and the two registries know which workload calls them.
  - `NODE_TLS_REJECT_UNAUTHORIZED=0` goes away, because FleetView gets a CA bundle.
- **Negative / Trade-offs:**
  - Terraform gets a CA pool for services. The cluster gets cert-manager and the Google CAS
    issuer.
  - The clients that use NATS 4222 without TLS must change at the same time as the hub, or
    the hub accepts the two modes for one release.
  - Each service chart gets a certificate and a mount for it.
  - Each cloud service runs in the cluster and gets a certificate from the service CA.
  - Rule 6 of ADR-004-2 uses the certificates of this choice. The other rules of ADR-004-2
    and the zones of ADR-004-8 apply with a mesh and
    without a mesh.
- **Risks and Mitigations:**
  - **Risk:** A service does not reload its certificate, and its connections fail after a
    renewal.
    **Mitigation:** A test renews a certificate in a test environment for each service
    before production.
  - **Risk:** A service accepts a certificate of a vehicle as a certificate of a service.
    **Mitigation:** The service CA pool is separate. Each service trusts only that pool for
    calls from other services.
  - **Risk:** The work for each service is larger than the work for a mesh.
    **Mitigation:** Do the test of the mesh options before the work on the HTTP and gRPC services
    starts. NATS 4222 gets TLS in the two cases.

## References

- [NATS, TLS](https://docs.nats.io/running-a-nats-service/configuration/securing_nats/tls)
- [cert-manager](https://cert-manager.io/docs/)
- [Google Cloud, backend authenticated TLS and backend mTLS](https://docs.cloud.google.com/load-balancing/docs/backend-authenticated-tls-backend-mtls)
- [Google CAS issuer for cert-manager](https://github.com/cert-manager/google-cas-issuer)
- [Linkerd, automatic mTLS](https://linkerd.io/2-edge/features/automatic-mtls/)
- [Linkerd, protocol detection and opaque ports](https://linkerd.io/2-edge/features/protocol-detection/)
- [Linkerd, releases](https://linkerd.io/releases/)
- [Cloud Service Mesh](https://cloud.google.com/service-mesh/docs/overview)
- [Istio, ambient mode](https://istio.io/latest/docs/ambient/overview/)
- [GKE Autopilot, security](https://cloud.google.com/kubernetes-engine/docs/concepts/autopilot-security)
