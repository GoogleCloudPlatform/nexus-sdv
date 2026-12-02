# ADR-004-4: Give vehicles machine-to-machine access through mTLS endpoints and exact NATS permissions

| Field        | Value                                                                                                                                                                                                                                                                                                                                                                      |
| :----------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Status**   | Proposed                                                                                                                                                                                                                                                                                                                                                                   |
| **Date**     | 2026-11-16                                                                                                                                                                                                                                                                                                                                                                 |
| **Deciders** | To be named                                                                                                                                                                                                                                                                                                                                                                |
| **Related**  | [ADR-004-1](ADR-004-1-IAP%20Proxy%20for%20Non-vehicle%20access.md), [ADR-004-2](ADR-004-2%20ClusterIP%20isolation%20for%20internal%20cloud%20services.md), [ADR-004-5](ADR-004-5%20Boundaries%20of%20Control%20&%20Data%20Plane%20Components.md), [ADR-004-8](ADR-004-8%20Security%20Architecture.md), [ADR-004-9](ADR-004-9%20mTLS%20between%20Nexus%20SDV%20services.md) |

## Context and Problem Statement

A vehicle has no Google identity. It accesses the backend with a client certificate at three endpoints:

| Endpoint              | Use                                                | TLS handshake today                                  |
| --------------------- | -------------------------------------------------- | ---------------------------------------------------- |
| registration 8443     | Factory certificate for an operational certificate | Certificate optional: `allow_unauthenticated()`      |
| Keycloak 8443         | Operational certificate for an OIDC token          | Certificate optional: `KC_HTTPS_CLIENT_AUTH=request` |
| NATS 7422 (leaf link) | Messages between the vehicle and the cloud         | Certificate required: `verify: true`                 |

The connections use regional passthrough load balancers, and TLS ends in the pod. The client certificate must be mandatory at all three endpoints.

On the leaf link, auth-callout decides the permissions of each NATS connection. A vehicle shows two credentials there:

- The operational certificate gives the VIN.
- The OIDC token from Keycloak gives the realm roles. The callout validates the token at each connection to NATS (but not at every message publish) and determines the telemetry permissions from the roles.

The Nexus Bridge sends signals between the vehicle and the cloud. Cloud services use the same subjects from the cloud side. The state of the code today:

- The Bridge, the nexus-connectivity-agent and the cloud SDK build the pub/sub subjects
  `pubsub.<vin>.<topic>`.
- The wire code knows RPC subjects of the form `rpc.<vin>.<channel>`.
- auth-callout keeps registry grants only under `pubsub.<vin>.`.
- The callout has no rule for RPC subjects and no rule for the identity of a cloud service..
- Some client are not a leaf, e.g. the sample clients. They connect to NATS 4222 with a token only, and that port has no TLS..

This means that a mTLS connection alone does not limit what a vehicle can do. Without exact permissions, a vehicle or a cloud service could use the subjects of another vehicle or of another control.

The architecture today:

```mermaid
flowchart LR
    V["Vehicle"] -->|8443, certificate optional| REG["registration"]
    V -->|8443, certificate optional| KC["Keycloak"]
    V -->|7422 leaf link, certificate required, token| HUB["NATS hub"]
    NET["Internet"] -.->|4222 no TLS, 8222 no authentication| HUB
    NET -.->|8080, no listener| REG
    HUB <-->|auth callout| CO["auth-callout<br/>grants only under pubsub.VIN"]
    CO -.->|no rule| RPC["RPC subjects, cloud services"]
```

## Decision Drivers

1. A vehicle must access the backend without a Google identity.
2. A vehicle must use only subjects that contain its own VIN, taken from its certificate.
3. A topic must not give a vehicle a subject that another control owns, such as `telemetry.<vin>`.
4. A cloud service must use only the topics that it registered.
5. Each class of identity must have one place that issues its permissions.

## Decision Outcome

Chosen option: **mTLS endpoints with exact subjects from the grants in the scheme `pubsub.<vin>.<topic>`, with the VIN taken from the certificate**. It gives no subject beyond what the registry granted, and it keeps the scheme that the code has today. The vehicle endpoints stay passthrough load balancers with a mandatory client certificate.

The permissions come from two places. auth-callout issues the permissions of vehicles and cloud services. The hub configuration holds the permissions of platform components.

| Connection          | Identity                                                                                                      | Permissions                                                                                              | Issued by         |
| ------------------- | ------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- | ----------------- |
| Vehicle (leaf link) | Operational certificate. The VIN comes from the CN                                                            | `pubsub.<vin>.<topic>` and `rpc.<vin>.<channel>` for the topics and channels in the grant of the vehicle | auth-callout      |
| Vehicle (leaf link) | Operational certificate                                                                                       | The control subject `registry.<vin>.>`                                                                   | auth-callout      |
| Vehicle (leaf link) | Keycloak token. It gives the realm roles                                                                      | The telemetry subjects that the roles give, for the VIN from the certificate                             | auth-callout      |
| Cloud service       | Keycloak token of a client that has a role for cloud services. A service certificate on port 4222 (ADR-004-9) | Publish and subscribe for the topics that it registered in nexus-registry, for the VINs that offer them  | auth-callout      |
| Platform component  | Fixed NATS user in the hub configuration, one for each component. A service certificate on port 4222.         | The subjects that the component uses, and no more                                                        | Hub configuration |

The leaf link on port 7422 is the only connection into the hub from outside the cluster. A client that is not a leaf uses a local NATS leaf. Keycloak 8443 stays a vehicle endpoint,
because the vehicle gets its token there.

This record uses two words for the components in the cloud:

- A platform component is a component that the platform deploys and that connects to the hub: the nats-bigtable-connector, nexus-registry, auth-callout, the FleetView server and nexus-pubsub-consumer. Each has its own fixed NATS user in the hub configuration. It does not use the callout. The callout and the registry cannot use it, because they must connect before the callout can answer. The other four components  use fixed users in the hub configuration as today, but each gets its own user (ADR-004-5).
- A cloud service is a service that registers topics in nexus-registry to exchange messages with vehicles. It connects through the callout with a Keycloak token. It runs in the cluster and connects to the hub on port 4222, with a certificate from the service CA (ADR-004-9).

The callout issues exact subjects. It issues no wildcard on the topic token and none on the channel token. The Bridge subjects start with `pubsub` or `rpc`, so a topic cannot give a subject that another control owns. A list of reserved topic names is not necessary.

Assumption, to design: the name of the role for cloud services, and how a cloud service lists the VINs.

## Considered Options

### 1. Exact subjects from the grants in the scheme `pubsub.<vin>.<topic>` (Chosen)

```mermaid
flowchart LR
    V["Vehicle: operational certificate<br/>and Keycloak token"] -->|mTLS 7422 leaf link| HUB["NATS hub"]
    V -->|mTLS 8443, certificate required| REG["registration"]
    V -->|mTLS 8443, certificate required| KC["Keycloak"]
    CS["Cloud service: service certificate<br/>and Keycloak token"] -->|TLS 4222| HUB
    HUB -->|auth request| CO["auth-callout"]
    G[("grants: topics, channels")] --> CO
    CO -->|"pubsub.VIN.topic, rpc.VIN.channel"| HUB
```

**Pros**

- No subject beyond the grant.
- The Bridge, the nexus-connectivity-agent, the SDK and the documents do not change.
- A topic cannot collide with a platform subject, and no list of reserved names is necessary.
- nexus-pubsub-consumer keeps its subscription to `pubsub.>`.
- The grant is a list of subjects for each VIN today (`grant/grant.go:24-27`).

**Cons**

- A change of grants changes the permissions of a connection. The callout reads the grants
  at each connection.
- A client that is not a leaf must get a local leaf.

### 2. One wildcard for each vehicle

The callout issues `pubsub.<vin>.>` and `rpc.<vin>.>` to each vehicle.

**Pros**

- Simple, and no grant for each topic.

**Cons**

- A vehicle can use a topic that the registry did not grant.

### 3. The VIN as the last token: `<topic>.<vin>`

The subjects become `<topic>.<vin>` for pub/sub and `rpc.<channel>.<vin>` for RPC.

**Pros**

- The topic is the first token, so a subscription to one topic for all vehicles is
  `<topic>.*`.

**Cons**

- The Bridge, the nexus-connectivity-agent, the SDK, the documents and the test scripts
  change.
- A topic named `telemetry` gives the Nexus telemetry subject `telemetry.<vin>`. A list of
  reserved names must stop this.
- The Bridge subjects have no common first token. nexus-pubsub-consumer has no subject that
  covers them all.

### 4. Own first token for the Bridge subjects, with the VIN last

The Bridge subjects become `bridge.<topic>.<vin>` for pub/sub and `bridge.rpc.<channel>.<vin>` for RPC.

**Pros**

- A topic cannot collide with a platform subject, because all Bridge subjects start with `bridge`.

**Cons**

- The Bridge, the nexus-connectivity-agent, the SDK, the documents and the test scripts change.
- Each subject has one more token.

## Consequences

- **Positive:**
  - A vehicle without a correct certificate cannot open a TLS connection, and it gets no token.
  - Permissions follow the grants, for the RPC subjects too.
  - Each class of identity has one place for its permissions: the callout for vehicles and cloud services, the hub configuration for platform components.
  - The vehicle software and nexus-pubsub-consumer keep their subjects.
- **Negative / Trade-offs:**
  - The callout gets a rule for the RPC subjects and a rule for the identity of a cloud service.
  - registration removes `allow_unauthenticated()`, and its liveness probe uses `/health` on port 8888. NATS 4222 and 8222 and registration 8080 are no longer public.
  - Clients that use NATS 4222 today (token only, no TLS) must connect through a local NATS leaf on the leaf link. This applies to the sample vehicle client and the simulators.
  - The vehicle has two credentials at the hub: the certificate for the VIN and the token for the roles.
- **Risks and Mitigations:**
  - **Risk:** A device cannot operate a NATS leaf. It then has no connection to the hub.
    **Mitigation:** Make a list of these devices before port 4222 is closed. Each one onnects through a gateway that operates the leaf.
  - **Risk:** `CLIENT_ENFORCEMENT=log` gives empty permissions, which NATS treats as allow-all (`base-services/auth-callout/decide.go:20-35`, `decide_test.go:33-42`).
    **Mitigation:** Set `enforce` before these rules go live.
  - **Risk:** A vehicle client sends the certificate only on the token request, and other requests to Keycloak fail with `required`.
    **Mitigation:** Test `aaos/nexus-connectivity-agent` and `sample-clients/vehicle-client` against `required` before the change.

## References

- [NATS, subjects](https://docs.nats.io/nats-concepts/subjects)
- [NATS, leaf nodes](https://docs.nats.io/running-a-nats-service/configuration/leafnodes)
- [NATS, TLS](https://docs.nats.io/running-a-nats-service/configuration/securing_nats/tls)
- [Google Cloud, load balancing mTLS](https://docs.cloud.google.com/load-balancing/docs/mtls)
