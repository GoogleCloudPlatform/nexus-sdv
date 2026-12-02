# ADR-004-2 ClusterIP isolation for internal cloud services

| Field        | Value       |
| :----------- | :---------- |
| **Status**   | Proposed    |
| **Date**     | 2026-11-16  |
| **Deciders** | To be named |
| **Related**  |             |

## Context and Problem Statement

Inside the cluster and at its edge, few controls limit traffic. There is no NetworkPolicy in a chart, and traffic between services is unencrypted. The platform has no service mesh.

Which controls must isolate the workloads?

The state today:

- Five Services are public `LoadBalancer` Services: Keycloak, FleetView, NATS, registration  
    and factory-helper.  vin-registry and nexus-registry are  
    `ClusterIP` Services.
- The firewall rule `allow-lb-ingress` opens 8080, 8443, 4222 and 7422 to `0.0.0.0/0`, with no target tags.
- The GKE control plane has a public endpoint. The authorized networks admit all Google Cloud public ranges.
- Cloud SQL has a public IP address.
- external-dns has `roles/dns.admin` on the GCP project.
- vin-registry and nexus-registry have no authentication on their REST interfaces.

This setup means that a pod can connect to every other pod. A pod that an attacker controls  
can add VINs to the fleet in vin-registry and can change the grants of vehicles in  
nexus-registry. Ports and addresses are public without a reason.

The architecture today:

```mermaid
flowchart LR
    NET["Internet, 0.0.0.0/0"] --> KC["Keycloak<br/>public LoadBalancer"]
    NET --> FV["FleetView<br/>public LoadBalancer"]
    NET --> HUB["NATS hub<br/>public: 4222, 8222, 7422"]
    NET --> REG["registration<br/>public LoadBalancer"]
    NET --> FH["factory-helper<br/>public LoadBalancer"]
    NET --> SQL[("Cloud SQL<br/>public IP address")]
    NET --> CP["GKE control plane<br/>public endpoint"]
    subgraph cl["Cluster: no NetworkPolicy"]
        POD["Each pod"] -->|no rule, no credential| VR["vin-registry"]
        POD -->|no rule, no credential| NR["nexus-registry"]
    end
```

## Decision Drivers

1. A pod must connect only where a rule permits it.
2. Internal cloud services must have no public IP address.
3. NATS must continue to operate.
4. Each rule must be possible alone. A rule that uses ADR-004-9 is the exception.

## Decision Outcome

Chosen option: **Private `ClusterIP` Services with default-deny NetworkPolicy and a smaller edge**. NetworkPolicy includes NATS. The rules:

| Rule | Control                                                                                                                                                                  |
| ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 1    | Each namespace gets a default-deny NetworkPolicy and one allow rule for each connection that the platform uses                                                           |
| 2    | `allow-lb-ingress` opens only the vehicle ports that stay public (ADR-004-4)                                                                                             |
| 3    | Cloud SQL has no public IP address                                                                                                                                       |
| 4    | The GKE control plane accepts only named authorized networks                                                                                                             |
| 5    | external-dns gets `dns.admin` on its zone, not on the project                                                                                                            |
| 6    | vin-registry and nexus-registry get authentication                                                                                                                       |
| 7    | All services of Nexus SDV in the cluster, with the server of FleetView, run on private `ClusterIP` Services. The vehicle endpoints are the only public ports (ADR-004-4) |

Rule 6 uses two credentials. Each caller shows its service certificate (mutual TLS, ADR-004-9). A cloud service also sends its Keycloak token to nexus-registry. Rule 6 is not possible alone, because it uses the certificates of ADR-004-9. Until they are available, rule 1 is the only control on the two registries.

Rule 7 gives this exposure for each Service:

| Service                       | Today                                   | After the change                                                            |
| ----------------------------- | --------------------------------------- | --------------------------------------------------------------------------- |
| Keycloak                      | Public `LoadBalancer`: 8080, 8443, 9000 | `ClusterIP` behind the L7 load balancer (ADR-004-1). 8443 for vehicles only |
| FleetView (`data-web-client`) | Public `LoadBalancer`                   | `ClusterIP` behind the L7 load balancer (ADR-004-1)                         |
| NATS hub                      | Public `LoadBalancer`: 4222, 8222, 7422 | Only 7422 (leaf link) is public (ADR-004-4)                                 |
| registration                  | Public `LoadBalancer`: 8443, 8080       | Only 8443 is public (ADR-004-4)                                             |
| factory-helper                | Public `LoadBalancer`                   | `ClusterIP` behind the L7 load balancer, path 4 (ADR-004-1)                 |
| vin-registry, nexus-registry  | `ClusterIP`                             | `ClusterIP`, no change                                                      |

The only public load balancers are the vehicle endpoints (ADR-004-4) and the L7 load
balancer for persons, external systems and factory tools (ADR-004-1). Integrations between backends use
ADR-004-3. Which services talk over NATS and which over their `ClusterIP` address is not
decided here. TLS between services is not part of this record. ADR-004-9 decides it.

## Considered Options

### 1. Private ClusterIP Services with NetworkPolicy and a smaller edge (Chosen)

GKE Autopilot enforces NetworkPolicy with Dataplane V2. NetworkPolicy does not give
the identity of a workload. The service certificates of ADR-004-9 give it.

```mermaid
flowchart LR
    V["Vehicle"] -->|mTLS| NLB["Passthrough LBs"]
    P["Persons, external systems,<br/>factory tools"] -->|HTTPS| ALB["L7 load balancer"]
    subgraph cl["Cluster: ClusterIP only"]
        subgraph ns["namespace: default-deny"]
            A["Pod A"] -->|allow rule| B["Pod B"]
            C["Pod C"] -. denied .-> B
        end
    end
    NLB --> cl
    ALB --> cl
```

**Pros**

- Works also for NATS.
- Each rule is independent, but not rule 6.
- No internal service has a public IP address.

**Cons**

- NetworkPolicy controls which pod connects, not which workload identity connects.
- The services must give their own metrics.

### 2. The authorization policy of a service mesh in place of NetworkPolicy

A mesh, for example the managed Istio of Google or Linkerd, has rules that use the identity
of a workload.

**Pros**

- The rules use the identity of a workload, not only the pod.
- Traffic metrics from the mesh.

**Cons**

- The decision for a mesh is not made. ADR-004-9 examines it.
- A workload outside the mesh has no rule.

### 3. Keep the public LoadBalancer Services

Each service keeps its own public `LoadBalancer`, as today.

**Pros**

- No change.

**Cons**

- Five Services stay public, and each pod can connect to every other pod.

## Consequences

- **Positive:**
  - A pod can connect only where a rule permits it.
  - The edge has only the ports that ADR-004-1 and ADR-004-4 keep.
  - A pod that an attacker controls cannot call vin-registry or nexus-registry without a
    rule and a credential.

- **Negative / Trade-offs:**
  - A new service must have its own NetworkPolicy.
  - Cloud Build and the operators must have a path into the control plane from the
    authorized networks, for example a private pool.
  - The callers of vin-registry and nexus-registry (registration, factory-helper,
    FleetView, cloud services) must show a service certificate. A cloud service also sends
    its Keycloak token.

- **Risks and Mitigations:**
  - **Risk:** A missing allow rule stops a real connection.
    **Mitigation:** Make a list of the connections first, and test each namespace in a test environment before production.
  
## References

- [GKE network policy](https://cloud.google.com/kubernetes-engine/docs/how-to/network-policy)