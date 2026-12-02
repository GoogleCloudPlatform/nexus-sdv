# ADR-004-7: Let the Fleet-UI and downstream analytics read telemetry through BigQuery

| Field        | Value                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| :----------- | :----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Status**   | Proposed                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| **Date**     | 2026-11-16                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| **Deciders** | To be named                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| **Related**  | Base records: [ADR-0008](ADR-004-7%20Bigtable%20use%20by%20Fleet-UI%20and%20downstream%20analytics/0008-read-telemetry-through-data-api.md) (this record replaces its decision), [ADR-0007](ADR-004-7%20Bigtable%20use%20by%20Fleet-UI%20and%20downstream%20analytics/0007-deliver-telemetry-at-least-once.md), [ADR-0020](ADR-004-5%20Boundaries%20of%20Control%20&%20Data%20Plane%20Components/0020-define-the-data-api-service-boundary.md), [ADR-0022](ADR-004-5%20Boundaries%20of%20Control%20&%20Data%20Plane%20Components/0022-define-the-nats-bigtable-connector-boundary.md). [ADR-004-2](ADR-004-2%20ClusterIP%20isolation%20for%20internal%20cloud%20services.md), [ADR-004-5](ADR-004-5%20Boundaries%20of%20Control%20&%20Data%20Plane%20Components.md), [ADR-004-6](ADR-004-6%20Fleet-UI%20placement%20and%20data%20streaming.md), [ADR-004-8](ADR-004-8%20Security%20Architecture.md), [ADR-004-9](ADR-004-9%20mTLS%20between%20Nexus%20SDV%20services.md) |

## Context and Problem Statement

The Bigtable table `telemetry` holds the telemetry of all vehicles. The row key is
`<vin>#<timestamp>` (`base-services/data-api/src/service/bigtable.go:81-92`).

One component writes the table: the nats-bigtable-connector
(`iac/helm/nats-bigtable-connector/templates/configmap-template.yaml:190-198`).

Today there are two read paths:

| Read path            | Clients                         | Authorization                                                                                                              |
| -------------------- | ------------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| data-api (gRPC)      | trip_analyzer, data-api-sampler | Keycloak token with the role `factory-operator` (`base-services/data-api/src/auth/auth.go:162-180`). No check for each VIN |
| Direct Bigtable read | FleetView (the Fleet-UI)        | Group ACLs from Cloud SQL (`sample-clients/data-web-client/src/lib/acl.ts:20-27`), and the role `roles/bigtable.reader`    |

FleetView reads Bigtable on internal parts of the Bigtable SDK
(`sample-clients/data-web-client/src/lib/bigtable-reversed.ts:35-168`). The fleet list
reads the full table and then one row for each vehicle (`src/lib/devices.ts:16-36`).

data-api has one server-streaming RPC, `GetTelemetryData` (`proto/data-api.proto:10-24`). It
has no pagination. A lookback limit of 365 days is the only bound
(`base-services/data-api/src/main.go:63`). data-api is not a part of Nexus SDV.

No read path uses BigQuery today.

This setup means that two authorization models protect the same data, and the models do
not agree when no ACL is set (`src/lib/devices.ts:10-26` against
`src/app/api/registry/vins/route.ts:27-30`). No path is made for analytics on the full
fleet: one reads the full table in the application, and the other gives each token each
vehicle.

The architecture today:

```mermaid
flowchart LR
    HUB["NATS hub"] --> C["nats-bigtable-connector<br/>only writer"] --> BT[("Bigtable telemetry")]
    FV["FleetView server<br/>group ACLs from Cloud SQL"] -->|direct read, roles/bigtable.reader| BT
    TA["trip_analyzer, data-api-sampler"] -->|gRPC + token| API["data-api<br/>role factory-operator, no check for each VIN"]
    API -->|read| BT
```

## Decision Drivers

1. Each production read of telemetry must use one authorization model.
2. A reader must see only the vehicles that it has permission to see.
3. Applications must not use internal parts of the Bigtable SDK.
4. Analytics clients must not use Bigtable roles.
5. The primary read path must do analytics on the full fleet, not only reads for one vehicle.
6. One writer must set the row format.

## Decision Outcome

Chosen option: **BigQuery is the primary read path, and data-api is a lightweight option for
tests**. BigQuery gives one query language for the Fleet-UI and for analytics. IAM on
one dataset authorizes all readers. The limit for each user of FleetView stays in the
server of FleetView (ADR-004-6). data-api stays small, because no production read uses it.

| Caller                            | Access today                                  | Access after the change                                           |
| --------------------------------- | --------------------------------------------- | ----------------------------------------------------------------- |
| nats-bigtable-connector           | Write to Bigtable, only writer                | Write to Bigtable, only writer (ADR-0022)                         |
| FleetView (the Fleet-UI)          | Direct Bigtable read, `roles/bigtable.reader` | BigQuery, with the service account of FleetView. No Bigtable role |
| New downstream analytics services | --------------------------------------------- | BigQuery, each with its own service account. No Bigtable role     |
| trip_analyzer, data-api-sampler   | data-api, with the role `factory-operator`    | data-api as a test option, each with its own Keycloak role        |
| Tests                             | --------------------------------------------- | data-api                                                          |

Bigtable stays the store that the connector writes. How BigQuery gets the data is not
decided. Assumption, to design: one of these two ways.

| Way                                     | For                                                                | Against                                                            |
| --------------------------------------- | ------------------------------------------------------------------ | ------------------------------------------------------------------ |
| An external table on the Bigtable table | One copy of the data. No pipeline                                  | Each query reads Bigtable. The query time is an assumption to test |
| A copy through Bigtable change streams  | Queries do not load Bigtable. Partitions and clusters are possible | A pipeline to operate. A second copy of the data, with a delay     |

Authorization on the primary read path is IAM on the BigQuery dataset. Assumption, to design:
row-level security or authorized views give a reader only the vehicles of its groups. The
server of FleetView uses the same group data for its filter (ADR-004-6).

The group data is in Keycloak (users in groups) and in Cloud SQL (vehicles in groups). How
it gets into BigQuery is not decided. The owner of the BigQuery read path is also not
decided: the dataset, the table definition and a possible pipeline. The two decisions come
together with the mechanism (ADR-004-5).

data-api is not a part of Nexus SDV. It is a lightweight option for tests and samples, and
it is not for production reads. It gets no work for production reads. TLS for data-api is not part of this record. ADR-004-9
decides TLS between services.

One rule applies to data-api:
only factory-helper uses the role `factory-operator`, so data-api must not accept it. Each
client of data-api gets its own role in Keycloak. The names of the roles are not decided.

## Considered Options

### 1. BigQuery is the primary read path, data-api is a test option (Chosen)

```mermaid
flowchart LR
    HUB["NATS hub"] --> C["nats-bigtable-connector<br/>only writer"] --> BT[("Bigtable telemetry")]
    BT -->|external table or change streams| BQ[("BigQuery<br/>primary read path")]
    FV["FleetView server"] -->|query, service account| BQ
    AN["Downstream analytics"] -->|query, service account| BQ
    T["Tests, trip_analyzer,<br/>data-api-sampler"] -->|gRPC + token| API["data-api<br/>test option"]
    API -->|read| BT
```

**Pros**

- One query language for the Fleet-UI and for analytics, and IAM on one dataset for all
  readers.
- Analytics on the full fleet without a full table read in the application.
- FleetView no longer uses internal parts of the Bigtable SDK.
- No production client uses a Bigtable role.
- data-api gets no work for production.

**Cons**

- BigQuery is a new component of the read path, with a cost for each query.
- BigQuery is not made for reads of one row with a short response time.
- The way from Bigtable to BigQuery, its owner and the way of the group data are not
  decided.
- The API routes of FleetView change.

### 2. data-api is the only read path

data-api gets authorization for each VIN, pagination, a row limit and TLS. FleetView and
analytics clients call data-api. This was the decision of ADR-0008.

**Pros**

- One query implementation and one authorization model.
- Short response time for reads of one vehicle.

**Cons**

- data-api is not a part of Nexus SDV, but it gets all the work.
- No analytics on the full fleet. A client must read each vehicle.

### 3. Each client reads Bigtable

**Pros**

- One service less.

**Cons**

- Each client has its own authorization code and a Bigtable role.

### 4. Keep the two paths

**Pros**

- No work.

**Cons**

- Two authorization models that do not agree.

## Consequences

- **Positive:**
  - The service account of FleetView no longer uses `roles/bigtable.reader`.
  - New analytics services use one authenticated path with SQL.
  - data-api stays small.
- **Negative / Trade-offs:**
  - Terraform gets a BigQuery dataset, the IAM bindings for each reader, and the external
    table or the pipeline.
  - FleetView can move only after the BigQuery read path is available.
  - Keycloak gets one role for each client of data-api. trip_analyzer and data-api-sampler
    stop the use of `factory-operator`.
  - The base record ADR-0008 and the boundary in ADR-0020 no longer agree with this record.
- **Risks and Mitigations:**
  - **Risk:** The pages of FleetView become slow, because a BigQuery query has a longer
    response time than a Bigtable read.
    **Mitigation:** Measure the fleet list and the device page in a test environment before
    FleetView moves. Live data does not use this path (ADR-004-6).
  - **Risk:** The cost of the queries increases with the size of the table.
    **Mitigation:** Each query has a time range and a VIN filter. A copy can have
    partitions by time and clusters by VIN.
  - **Risk:** With a copy, BigQuery shows data with a delay.
    **Mitigation:** Measure the delay. Live data comes from NATS, not from BigQuery.
  - **Risk:** A person thinks that data-api is a production path.
    **Mitigation:** Its README says that it is a test option.
  - **Risk:** Analytics reads data that is not complete. The connector reads core NATS, so
    a message that arrives while the connector is down is lost.
    **Mitigation:** Delivery at least once through JetStream (ADR-0007).

## References

- [BigQuery, external tables on Bigtable](https://cloud.google.com/bigquery/docs/external-data-bigtable)
- [Bigtable change streams to BigQuery](https://cloud.google.com/dataflow/docs/guides/templates/provided/cloud-bigtable-change-streams-to-bigquery)
- [BigQuery, row-level security](https://cloud.google.com/bigquery/docs/row-level-security-intro)
- [BigQuery, authorized views](https://cloud.google.com/bigquery/docs/authorized-views)
- [Bigtable, schema design](https://cloud.google.com/bigtable/docs/schema-design)
- [NATS, Core NATS](https://docs.nats.io/nats-concepts/core-nats)
- [NATS, JetStream](https://docs.nats.io/nats-concepts/jetstream)
