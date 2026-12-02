# ADR-004-6: Make the Fleet-UI a core component that owns no platform data, and stream live data with server-sent events

| Field        | Value                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| :----------- | :----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Status**   | Proposed                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| **Date**     | 2026-11-16                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| **Deciders** | To be named                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| **Related**  | Base records:  [ADR-004-1](ADR-004-1-IAP%20Proxy%20for%20Non-vehicle%20access.md), [ADR-004-2](ADR-004-2%20ClusterIP%20isolation%20for%20internal%20cloud%20services.md), [ADR-004-5](ADR-004-5%20Boundaries%20of%20Control%20&%20Data%20Plane%20Components.md), [ADR-004-7](ADR-004-7%20Bigtable%20use%20by%20Fleet-UI%20and%20downstream%20analytics.md), [ADR-004-8](ADR-004-8%20Security%20Architecture.md), [ADR-004-9](ADR-004-9%20mTLS%20between%20Nexus%20SDV%20services.md) |

## Context and Problem Statement

FleetView is fleet management dashboard. It shows the fleet, the telemetry of a vehicle and the vehicle registry to platform operators.

Its README calls it a sample (`sample-clients/data-web-client/README.md:3`), and it is in
`sample-clients/`. But the platform uses it:

vin-registry writes to the `vehicle_groups` table in the database `nexus_acl` of FleetView, with the database user of FleetView . 
The pipeline of FleetView creates that table, so in a deployment vin-registry waits for FleetView.

FleetView is on the public edge. Its Service is a public `LoadBalancer`, and an Ingress serves the hostname.

FleetView reads four sources: Bigtable directly, Cloud SQL, vin-registry over HTTP and NATS
for `scoring.*`. It does not use data-api.

FleetView has no live telemetry. The device page polls every 30 seconds, and the fleet page loads one time. Its server subscribes to `scoring.*` and sends server-sent events to the browser . That stream has no filter for each user.

This setup means that the place of FleetView is not clear: a sample by name, a part of the platform in use. vin-registry cannot deploy without it. It also means that each signed-in user gets the `scoring` messages for all vehicles.

The architecture today:

```mermaid
flowchart LR
    B["Browser"] -->|HTTPS, public LoadBalancer| FV["FleetView server"]
    B -.->|poll, 30 seconds| FV
    FV -->|direct read| BT[("Bigtable")]
    FV --> SQL[("Cloud SQL: nexus_acl<br/>vehicle_groups")]
    FV -->|HTTP| VR["vin-registry"]
    VR -->|writes with the database user of FleetView| SQL
    HUB["NATS hub"] -->|scoring, all vehicles| FV
    FV -->|server-sent events, no filter| B
```

## Decision Drivers

1. A component must not use a table that the pipeline of a different component makes.
2. vin-registry must deploy without the Fleet-UI.
3. The place of the Fleet-UI in Nexus SDV must be clear.
4. The browser must not have a NATS credential.
5. The hub must not get a new public port.
6. A user must get only the vehicles that the groups of the user permit.

## Decision Outcome

Chosen option: **The Fleet-UI is a core component behind the L7 load balancer that owns no platform data, and its server streams live data as server-sent events**. The platform uses FleetView as its fleet dashboard today, and this option uses no NATS credential in the browser.

| Aspect             | Today                                                        | Decision                                                                                                         | Record               |
| ------------------ | ------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------- | -------------------- |
| Place in Nexus SDV | A sample in `sample-clients/` that `deploy-all` deploys      | A core component: the operator UI of Nexus SDV                                                                   | This record          |
| Network placement  | Public `LoadBalancer` and an Ingress                         | `ClusterIP` Service behind the L7 load balancer with IAP, path 1                                                 | ADR-004-1, ADR-004-2 |
| Platform data      | Owns the database `nexus_acl` and the table `vehicle_groups` | Owns no platform data. vin-registry owns `vehicle_groups`, and FleetView reads it with a read-only database user |                      |
| Live data          | 30-second poll. `scoring.*` as server-sent events, no filter | Server-sent events from the server of FleetView, filtered for each user                                          |                      |
| NATS identity      | The shared NATS user `connector`                             | Its own NATS user, with subscribe permission on the subjects that it shows                                       |                      |
| Owns               | ------------------------------------------------------------ | Its pages, its login flow and its filter for each user                                                           |                      |

FleetView is a core component of Nexus SDV. It moves out of `sample-clients/`, and its README no longer calls it a sample.

The filter for each user has two steps. Keycloak owns the membership of users in groups, and the `groups` claim of the token carries it. The server of FleetView then reads the vehicles of these groups from `vehicle_groups` in Cloud SQL, with its own read-only database user. This read is an exception to driver 1.

## Considered Options

### 1. Core component with no platform data, and server-sent events (Chosen)

The server of FleetView subscribes to NATS, filters for each user, and sends server-sent
events to the browser.

```mermaid
flowchart LR
    B["Browser"] -->|HTTPS, IAP| ALB["L7 load balancer"] --> FV["FleetView server<br/>filter for each user"]
    FV -->|server-sent events| B
    FV -->|HTTP| VR["vin-registry"]
    HUB["NATS hub"] -->|subscribe| FV
    FV -->|read-only database user| SQL[("Cloud SQL<br/>vehicle_groups")]
    VR -->|owns, writes| SQL
    FV -->|login| KC["Keycloak"]
```

**Pros**

- No NATS credential in the browser and no new public port.
- FleetView has the pattern for server-sent events in its code today.
- vin-registry deploys without FleetView.
- No dependency on the internal parts of Bigtable.

**Cons**

- FleetView gets the work of a core service: tests and a second replica.
- The filter for each user is in the server of FleetView (ADR-004-7).

### 2. The browser connects to NATS over WebSocket

```mermaid
flowchart LR
    B["Browser"] -->|WebSocket + NATS credential| HUB["NATS hub<br/>new public port"]
```

**Pros**

- No server between the browser and NATS.

**Cons**

- Each browser user must have a NATS credential.
- The hub must have one more public port.

### 3. The Fleet-UI owns its data access (today)

FleetView reads Bigtable, owns the ACL database and its tables, and polls every 30 seconds.

**Pros**

- No work.

**Cons**

- No live data.
- Two authorization models.
- vin-registry waits for FleetView.

## Consequences

- **Positive:**
  - Live data with no new credential type and no new public port.
  - The `scoring.*` stream no longer sends all vehicles to each user.
  - The place of the Fleet-UI is clear: a core component.
  - Scanners on the internet do not get to FleetView.
- **Negative / Trade-offs:**
  - The pipeline of FleetView no longer makes the `vehicle_groups` table. The migrations
    for this table move to vin-registry.
  - The NATS user of the FleetView server gets permission to subscribe to the telemetry
    subjects.
  - A user must authenticate two times: IAP, then Keycloak (ADR-004-1).
  - Replace `NODE_TLS_REJECT_UNAUTHORIZED=0` with a trusted CA bundle.
  - Add a probe on `/api/health` for the web container, tests and a second replica.
  - FleetView gets a read-only database user for `vehicle_groups`.
  - FleetView gets a service certificate for its calls to vin-registry and for NATS 4222.
  - The server of FleetView serves HTTPS to the L7 load balancer, with a certificate from
    the service CA (ADR-004-1).
  - FleetView moves out of `sample-clients/`.
  - `/api/maps-config` has no session check. Decide if it must have one.
- **Risks and Mitigations:**
  - **Risk:** Each open page holds a connection and a NATS subscription.
    **Mitigation:** The server of FleetView shares one NATS subscription between the open
    pages.
  - **Risk:** The schema of `vehicle_groups` changes, and FleetView reads columns that are
    not there.
    **Mitigation:** vin-registry owns the schema version. FleetView reads only the columns
    that the schema of vin-registry documents.

## References

- [MDN, server-sent events](https://developer.mozilla.org/en-US/docs/Web/API/Server-sent_events)
- [NATS, WebSocket](https://docs.nats.io/running-a-nats-service/configuration/websocket)
