# ADR-004-1: **Put Nexus Admin interfaces and endpoints for external systems behind IAP enabled L7 load balancer**

| Field        | Value                                                                                                                                                                                                                                                                                                                                                                                                     |
| :----------- | :-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Status**   | Proposed                                                                                                                                                                                                                                                                                                                                                                                                  |
| **Date**     | 2026-11-16                                                                                                                                                                                                                                                                                                                                                                                                |
| **Deciders** | To be named                                                                                                                                                                                                                                                                                                                                                                                               |
| **Related**  | [ADR-004-2](ADR-004-2%20ClusterIP%20isolation%20for%20internal%20cloud%20services.md), [ADR-004-3](ADR-004-3%20B2B%20access%20via%20Internal%20Load%20Balancer%20and%20Service%20Account%20IAM.md), [ADR-004-4](ADR-004-4%20Vehicle%20M2M%20access%20via%20mTLS%20endpoints.md), [ADR-004-8](ADR-004-8%20Security%20Architecture.md), [ADR-004-9](ADR-004-9%20mTLS%20between%20Nexus%20SDV%20services.md) |

## Context and Problem Statement

The Nexus-SDV backend is accessed by five groups of clients: 
	- vehicles 
	- vehicle owners
	- platform operators
	- external systems
	- factory tools
	
**

Today only vehicles and platform operators use the backend.

Vehicles use client certificates to get OIDC tokens. The NATleaf on the vehicle side sends the certificate and the token to the NATS hub: the certificate gives the VIN, and the token gives the roles (ADR-004-4).

Platform operators open the Keycloak admin UI and the FleetView dashboard through HTTPS on port 443, with login credentials.

Today there are no endpoints for vehicle owners or external systems. A subsequent stage adds them.

All endpoints are public through the Ingress and the load balancer of their GKE Services. No endpoint uses IAP.

This setup means that only the Keycloak admin UI and the FleetView web application authenticate platform operators. Thus each request from the internet gets to these UIs, also requests from a caller without Google credentials. An attacker can use this to guess passwords and for **denial-of-service attacks.**

**

The architecture today:



```mermaid
flowchart LR
    OP["Platform operator"] -->|HTTPS 443, login| PUB["Ingress and public LoadBalancer Services (1)"]
    SC["Internet scanner, attacker"] -.->|no check at the edge| PUB
    PUB --> FV["FleetView<br/>checks the login"]
    PUB --> KA["Keycloak admin UI<br/>checks the login"]
    FT["Factory tool"] -->|HTTPS + Keycloak token| FHL["Public LoadBalancer Service (2)"]
    SC -.->|no check at the edge| FHL
    FHL --> FH["factory-helper<br/>checks the token"]
    V["Vehicle"] -->|mTLS 8443| NLB["Passthrough LoadBalancer Services (3)"]
    V -->|token, and the certificate on the leaf link| NLB
    NLB -->|8443| KC["Keycloak"]
    NLB -->|7422, 4222| HUB["NATS hub"]
```

Notes to the diagram:

1. FleetView and Keycloak each have an Ingress, because a person opens their admin UIs in a browser. The Ingress gives a Google-managed certificate on port 443, and the pod serves HTTP behind it.
2. factory-helper has no Ingress. It ends TLS in its own process on port 8443, with a certificate from the server CA, behind a passthrough load balancer. Its callers are scripts and not browsers.
3. The vehicle endpoints must keep TLS in the pod, because registration, Keycloak Vehicle port (8443) and the NATS leafnode port (7422) must see the client certificate of the vehicle. Thus they are behind passthrough load balancers. factory-helper has no such constraint. It checks only a Keycloak token, which is in the request. Thus an L7 load balancer in front of factory-helper is possible.
4. factory-helper reads no client certificate today: it checks only a Keycloak token, which is in the request. Thus an L7 load balancer in front of factory-helper is possible. On path 4, that load balancer does the check of the client certificate of the factory tool.

## Decision Drivers

1. Admin UIs should have an additional layer of protection against malicious requests.
2. Requests reaching the admin related Nexus SDV services should be restricted to those coming from genuine users.
3. Fleetview users’ access must stay restricted to the fleets that they are allowed to see.
4. Vehicles should be able to access NATS without Google identities.

## Decision Outcome

Chosen option: One L7 load balancer (an external Application Load Balancer) with four scoped paths, three of them with IAP.

It puts Google identities at the edge of paths 1 to 3, and IAP is set for each backend service. Each path has its own backend service, so one path cannot use the APIs of another. Paths 1 to 3 each have their own IAM binding. Path 4 has a check of the client certificate.

Keycloak's port 8443 accepts only clients with a certificate from the registration CA.

| Path | Caller                     | Entry point                                                                      | Kubernetes Service            | IAP |
| ---- | -------------------------- | -------------------------------------------------------------------------------- | ----------------------------- | --- |
| 1    | Platform operator          | `fleetview.<domain>` (web app and web app APIs)                                  | `data-web-client` (ClusterIP) | Yes |
| 1    | Platform operator          | `keycloak-admin.<domain>`: `/admin/`, `/realms/master/`                          | `keycloak-admin` (ClusterIP)  | Yes |
| 2    | Vehicle owner (mobile app) | `app-api.<domain>` (the APIs for the phone)                                      | To be named (ClusterIP)       | Yes |
| 3    | External B2B system        | `b2b.<domain>` (scoped B2B HTTPS endpoints)                                      | To be named (ClusterIP)       | Yes |
| 4    | Factory tool               | `factory.<domain>` (the API of factory-helper)                                   | `factory-helper` (ClusterIP)  | No  |
| ---- | Token validators, browsers | `keycloak-ui.<domain>`: `/realms/sdv-telemetry/`, `/resources/`, `/.well-known/` | `keycloak-public` (ClusterIP) | No  |

The load balancer connects to the Services with HTTPS. It does a check of the certificate of each backend against the service CA (backend authenticated TLS, ADR-004-9). Until the service certificates are available, the automatic network-level encryption of Google is the only protection of this traffic.

Path 4 is for the factory tools. A factory tool is a machine with a Keycloak token and no Google identity, so this path has no IAP. Each factory tool has a client certificate, and the load balancer checks it (mTLS at the edge). factory-helper checks the token with the role factory-operator, as it does today.

A CA pool in CA Service that is only for factory tools issues these certificates. It is not the server CA, the factory CA, the registration CA or the service CA. ADR-004-8 lists the trust anchors.

Assumption, to design and to test: the load balancer checks client certificates for each frontend, not for each path. There are two ways. Path 4 gets its own frontend that refuses a request without a correct certificate. Or one frontend passes the result of the check to a rule for path 4.

The APIs for the phone and the B2B endpoints have no name and no owner yet. Each must have an owner and a scope before it gets a Service.

Assumption, to test: IAP with Google identity works for the vehicle owners of path 2 and the external systems of path 3. These callers are usually not Google users. If they are not, paths 2 and 3 must use another identity source or a Keycloak token check behind the same load balancer.

## Considered Options

### 1. One load balancer, four scoped paths, three of them with IAP (Chosen)

```mermaid
flowchart LR
    OP["Platform operator"] -->|HTTPS| ALB["L7 load balancer"]
    VO["Vehicle owner (app)"] -->|HTTPS| ALB
    B2B["External B2B system"] -->|HTTPS| ALB
    FT["Factory tool"] -->|mTLS + Keycloak token| ALB
    ALB -->|IAP, path 1| FV["data-web-client, keycloak-admin"]
    ALB -->|IAP, path 2| PA["phone APIs"]
    ALB -->|IAP, path 3| BA["B2B endpoints"]
    ALB -->|client certificate, no IAP, path 4| FH["factory-helper"]
    ALB -->|no IAP| KP["keycloak-public"]
    V["Vehicle"] -->|mTLS, passthrough 8443| KC["Keycloak pods"]
    V -->|mTLS, passthrough 7422 leaf link, token| HUB["NATS hub"]
```

**Pros**

- Google identity at the edge for the callers of paths 1 to 3.
- A separate IAM binding for each of paths 1 to 3, and a client certificate for each factory tool on path 4.
- Token validators get the keys without IAP, e.g. for vehicle authentication.

**Cons**

- A user must authenticate two times: IAP, then Keycloak.
- Keycloak gets two Services on the same pods.
- the feasibility of IAP based access for the vehicle owners and the B2B systems must be investigated.

### 2. IAP replaces Keycloak for persons

Keycloak stays only for vehicles and machine clients. FleetView reads the IAP header.

**Pros**

- One login for users.

**Cons**

- FleetView's login and its group ACLs mechanism must be redesigned. Group membership must come from Google groups instead of Keycloak.

### 3. No IAP, admin console on its own hostname

Keycloak's `hostname-admin` sets an admin hostname.

**Pros**

- Small change.

**Cons**

- No Google identity at the edge.
- `hostname-admin` only sets the URLs. It does not block access through other hostnames.

## Consequences

- **Positive:**
	- Scanners on the internet do not get to the admin console.
	- Keycloak and FleetView are no longer public LoadBalancer Services for the UI.
	- A path has its own backend service, so IAP, IAM and the certificate check apply for each path.
	
- **Negative / Trade-offs:**
  - Callers that use port 8443 without a certificate must move:
    - Cloud Build pipelines deploy keycloak and deploy fleetview call the keycloak admin API on 8443 to set up clients, roles and users jobs. Cloud Build must reach keycloak-admin behind IAP with a token for its service account, or move to a Job in the cluster. This is negative, because a deployment of the platform stops at this step until the change is made.
    - Cloud Build, keys for the nats-callout. The same pipeline fetches Keycloak’s public keys on 8443 and gives them to auth-callout. If that fetch fails, the callout gets no keys and cannot validate any token, so no vehicle can connect. 
    - The two provisioning scripts  keycloak-provision-client.sh and keycloak-provision-fleet-user.sh are run in a terminal. Today that only needs the admin password. Afterwards the scripts need a Google identity that may pass IAP, and the scripts must obtain and send an IAP token.
  - Terraform gets a another CA pool for the factory tools and the trust configuration for their certificates, for path 4. Each factory tool must get a certificate and must renew it.
  - Terraform gets a trust configuration with the service CA for the backend services. FleetView and Keycloak serve plain HTTP to the load balancer today. To serve HTTPS, each application needs a certificate, must load it, and must reload it when it is renewed. That is a change in the applications, not only in the infrastructure.
  
**Future optimizations and comments**
- Make Google an identity provider in Keycloak, so the Keycloak step has no password prompt.
- Paths 2 and 3 (vehicle owners and external B2B systems) use services that are not in the repository today.

## References

- [Google Cloud, load balancing mTLS](https://docs.cloud.google.com/load-balancing/docs/mtls)
- [Google Cloud, encryption to the backends](https://docs.cloud.google.com/load-balancing/docs/ssl-certificates/encryption-to-the-backends)
- [Google Cloud, backend authenticated TLS and backend mTLS](https://docs.cloud.google.com/load-balancing/docs/backend-authenticated-tls-backend-mtls)
- [Keycloak, reverse proxy: exposed paths](https://www.keycloak.org/server/reverseproxy)
- [Keycloak, hostname](https://www.keycloak.org/server/hostname)
- [Enabling IAP for GKE](https://docs.cloud.google.com/iap/docs/enabling-kubernetes-howto)



