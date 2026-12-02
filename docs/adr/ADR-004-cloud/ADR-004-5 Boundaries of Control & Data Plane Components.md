# ADR-004-5: Give each control plane and data plane component one boundary and one owner

| Field        | Value                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| :----------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **Status**   | Proposed                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| **Date**     | 2026-11-16                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| **Deciders** | To be named                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| **Related**  |  [ADR-004-2](ADR-004-2%20ClusterIP%20isolation%20for%20internal%20cloud%20services.md), [ADR-004-4](ADR-004-4%20Vehicle%20M2M%20access%20via%20mTLS%20endpoints.md), [ADR-004-6](ADR-004-6%20Fleet-UI%20placement%20and%20data%20streaming.md), [ADR-004-7](ADR-004-7%20Bigtable%20use%20by%20Fleet-UI%20and%20downstream%20analytics.md), [ADR-004-8](ADR-004-8%20Security%20Architecture.md), [ADR-004-9](ADR-004-9%20mTLS%20between%20Nexus%20SDV%20services.md) |

## Context and Problem Statement

The Nexus SDV backend has ten components in two planes:

- The control plane decides which vehicle the platform knows and what a connection can do:
  registration, factory-helper, vin-registry, Keycloak, auth-callout and nexus-registry.
- The data plane moves, stores and reads the vehicle data: the NATS hub, the
  nats-bigtable-connector, nexus-pubsub-consumer and FleetView.

FleetView is a core component of Nexus SDV (ADR-004-6). The primary read path to
the telemetry is BigQuery (ADR-004-7).

Today the boundaries between these components are not clear:

- Three services each hold a part of the identity of a vehicle. No service owns the
  lifecycle: there is no mechanism to revoke or retire vins.
- The services check the VIN with different rules: `^[A-Z0-9]{1,17}$` in auth-callout, `^[A-Za-z0-9-]{1,32}$` in vin-registry and up to 32 characters in factory-helper.
- vin-registry writes to `vehicle_groups`, a table of FleetView, with the database user of FleetView.
- FleetView reads Bigtable directly, with no service between it and the table.
- Three components share the NATS user `connector`: nats-bigtable-connector, nexus-pubsub-consumer, FleetView.
- vin-registry and nexus-registry have no authentication on their REST interfaces.

This means that a change in one component can break another component, and nobody sees it before. A revoke of a vehicle is not possible. factory-helper can issue a factory identity for a VIN that the callout refuses at NATS.

The architecture today, with the boundaries that are not clear:

```mermaid
flowchart LR
    FH["factory-helper<br/>VIN rule A"] -->|event| VR["vin-registry<br/>VIN rule B, no lifecycle"]
    REG["registration"] -->|event| VR
    CO["auth-callout<br/>VIN rule C"]
    VR -->|writes with the database user of FleetView| VG[("vehicle_groups<br/>table of FleetView")]
    FV["FleetView"] --> VG
    FV -->|direct read| BT[("Bigtable")]
    C["nats-bigtable-connector"] --> BT
    C --- U["shared NATS user: connector"]
    PC["nexus-pubsub-consumer"] --- U
    FV --- U
    POD["Each pod"] -.->|no authentication| VR
    POD -.->|no authentication| NR["nexus-registry"]
```

## Decision Drivers

1. Each piece of platform data must have one owner.
2. Vehicle identity, service grants and tokens must stay in different components.
3. A revoke and a retirement of a vehicle must be possible.
4. Each component must have its own identity, so that its permissions can be small.
5. A component must deploy without a component that only reads its data.

## Decision Outcome

Chosen option: **Keep the components, with one boundary and one owner for each**. The callers and the trust anchors of the components are different, so a merge combines
surfaces that must stay apart.

Control plane:

| Component      | Owns                                                                                             | Does not own                                                  |
| -------------- | ------------------------------------------------------------------------------------------------ | ------------------------------------------------------------- |
| registration   | The check of the factory certificate, the check of the CSR, the signing request                  | Vehicle identity, the CA key, the Keycloak and NATS addresses |
| factory-helper | The check of the operator token, the check of the CSR or the key generation, the signing request | The VIN rule                                                  |
| vin-registry   | Vehicle identity: `vin_events`, `vehicle_groups`, the lifecycle states, the one VIN rule         | Service grants                                                |
| Keycloak       | The realm, the clients, the roles, the groups of users and the tokens                            | Vehicle identity, certificate issuance                        |
| auth-callout   | The validation of the identity, the VIN and the NATS user JWT for each connection                | The grants. It reads them and does not make them              |
| nexus-registry | The service grants, in three JetStream key-value buckets                                         | Vehicle identity and its lifecycle                            |

Data plane:

| Component               | Owns                                                                                             | Does not own                                                             |
| ----------------------- | ------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------ |
| NATS hub                | The accounts, the leaf link, the JetStream store and the fixed NATS users of platform components | The permissions of vehicles and cloud services. auth-callout issues them |
| nats-bigtable-connector | The row format and the route from NATS to Bigtable. Only writer                                  | Reads of Bigtable                                                        |
| nexus-pubsub-consumer   | The proof of the pub/sub path: decode and log                                                    | Storage of `pubsub` messages. It is not decided                          |
| FleetView               | The core operator UI: its pages, its login flow and its filter for each user                     | Platform data (ADR-004-6)                                                |

Not a part of Nexus SDV:

| Component | Owns                                            | Does not own                                       |
| --------- | ----------------------------------------------- | -------------------------------------------------- |
| data-api  | A lightweight read option for tests and samples | Platform data, production reads, writes, live data |

BigQuery is not in these tables. The owner of the BigQuery read path is not decided. The decision comes together with the mechanism that moves the data into BigQuery (ADR-004-7).

Only factory-helper uses the role `factory-operator`. No other component accepts it
(ADR-004-7).

Rules for all components:

- One VIN rule applies in all services: `^[A-Z0-9]{1,17}$`, the rule of the callout.
- vin-registry gets the lifecycle states registered, active, revoked and retired.
- Which component reads the lifecycle state is not decided.. A read by registration is against driver 6. A read by the callout makes auth-callout a caller of vin-registry(ADR-004-2). What a reader does when vin-registry does not answer is also not decided.
- Each platform component gets its own fixed NATS user. A cloud service connects through the callout. ADR-004-4 tells what the two words mean.
- Keycloak owns the membership of users in groups. vin-registry owns which vehicle is in which group. FleetView reads `vehicle_groups` with its own read-only database user (ADR-004-6).
- The registration chain from the factory to the first leaf link has seven requirements

| Id  | Requirement                                                                                                          | Acceptance criterion                                                            |
| --- | -------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------- |
| R1  | One VIN rule in the whole chain                                                                                      | A VIN that the callout refuses is refused by factory-helper                     |
| R2  | The vehicle shows its factory certificate in the TLS handshake                                                       | A client without it cannot open a connection to registration                    |
| R3  | An operator can revoke a VIN, and the revoke has an effect at registration, Keycloak and the callout                 | A revoked VIN gets no new certificate and no new connection                     |
| R4  | The operational certificate renews before it ends                                                                    | A vehicle with a certificate near its end gets a new one without a factory step |
| R5  | The step that signs the operational certificate uses CA Service                                                      | No CA key is in a pod or in the Helm values                                     |
| R6  | Each step writes an event to vin-registry, and a lost write is visible                                               | A failed write is counted and an operator sees it                               |
| R7  | The SDV platform stores the private key of the vehicle in protected storage. Assumption, to check with the AAOS team | The key does not leave the vehicle                                              |

The platform asks of the SDV platform: the VIN in the certificate CN in the form `VIN:<vin> DEVICE:<id>`, a renewal call (R4) and the protected key (R7).

The hub stays one NATS server. The decision for a cluster comes the choice to run a cluster is postponed until a specific piece of work for that exists.

## Considered Options

### 1. Keep the components, one boundary and one owner for each (Chosen)

```mermaid
flowchart LR
    subgraph cp["Control plane"]
        FH["factory-helper"] -->|event| VR["vin-registry<br/>identity + lifecycle"]
        REG["registration"] -->|event| VR
        KC["Keycloak<br/>tokens, roles, groups"]
        NR["nexus-registry<br/>grants"] --> CO["auth-callout<br/>permissions"]
    end
    subgraph dp["Data plane"]
        HUB["NATS hub"] --> C["nats-bigtable-connector"] --> BT[("Bigtable")]
        BT -.->|way not decided| BQ[("BigQuery<br/>primary read path")]
        FV["FleetView"] --> BQ
    end
    V["Vehicle"] -->|certificates| REG
    V -->|leaf link| HUB
    HUB <-->|auth callout| CO
```

**Pros**

- Each piece of data has one owner.
- The vehicle path and the operator path stay separate.
- Stateless components (registration, factory-helper, auth-callout) have no data to lose.

**Cons**

- Two services issue certificates, and two registries stay.
- registration writes each vehicle to vin-registry. A failed write does not block the
  issuance, but an operator must see it.
- If requirement R3 of ADR-0029 is accepted, vin-registry becomes a dependency of the
  registration chain.

### 2. Merge components with similar roles

registration and factory-helper become one issuance service. vin-registry and
nexus-registry become one registry.

**Pros**

- Two deployments less.
- One signing model.

**Cons**

- One service then serves vehicles with mTLS and operators with OIDC. Its public surface
  and its trust anchors combine.
- One registry mixes identity with service grants. The two have different callers and
  different storage.

### 3. Keep the components as they are, with no owner

Each service keeps its part, as today.

**Pros**

- No work.

**Cons**

- A revoke stays impossible, and the VIN rules stay different.
- vin-registry waits for FleetView.

## Consequences

- **Positive:**
  - A revoke and a retirement become possible in one place.
  - One VIN rule from the factory to NATS.
  - vin-registry deploys without FleetView.
  - A new component adds one row to the tables.
- **Negative / Trade-offs:**
  - factory-helper and vin-registry change their VIN rule.
  - vin-registry and nexus-registry get authentication. Each caller shows its
    service certificate, and a cloud service also sends its Keycloak token (ADR-004-2).
  - vin-registry gets its own database user and owns the migrations of `vehicle_groups`.
    FleetView gets a read-only database user.
  - The NATS permissions of nexus-registry become smaller: from `$JS.API.>` to the API
    subjects of its three buckets.
  - auth-callout loads the Keycloak keys from a fixed set. It must get a reload, so that a
    key rotation does not make a redeploy necessary.
  - FleetView becomes a core component. It must meet the rules for core services
    (ADR-004-6).
  - Revoke and renewal (R3, R4) are not in the code today.
- **Risks and Mitigations:**
  - **Risk:** Most components have one replica, so a stop of one pod stops its function.
    **Mitigation:** Two replicas for the stateless services, vin-registry, Keycloak and
    FleetView.
    nexus-registry stays at one replica. Its grants are in the store, so a stop loses no
    grants.
  - **Risk:** `CLIENT_ENFORCEMENT` is `log` in auth-callout. A client without a VIN gets
    empty permissions, which NATS treats as allow-all.
    **Mitigation:** Set `enforce`.
  - **Risk:** The write from registration to vin-registry does not block the issuance, so
    vin-registry can miss a certificate.
    **Mitigation:** Count each failed write and show it to an operator (R6).

## References

- [NATS, auth callout](https://docs.nats.io/running-a-nats-service/configuration/securing_nats/auth_callout)
- [NATS, JetStream](https://docs.nats.io/nats-concepts/jetstream)
