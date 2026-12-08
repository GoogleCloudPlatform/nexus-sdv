# ADR-0002: Define End-to-End System Boundaries, Wire Contracts, and Discovery Scope

| Field | Value |
| :--- | :--- |
| **Status** | Proposed |
| **Date** | 2026-12-08 |
| **Deciders** | @timkl7, @fhaubner, @Karsten1987, @danielelhsvaltech |
| **Related** | [ADR-0001](0001-repository-governance-and-language-policy.md), [ADR-0003](0003-vehicle-os-target-matrix.md), PR #90, PR #92 |

## Context and Problem Statement

Nexus SDV is evolving from a cloud telemetry reference into a cloud runtime for Android Automotive OS (AAOS) Software-Defined Vehicle (SDV) workloads, supporting telemetry, bidirectional pub/sub, RPC, and future over-the-air updates.
Today, `.proto` schemas are duplicated across services and Helm charts, NATS subject formats differ between documentation and prototypes, and onboard (`sdv/`) and cloud (`cloud/`) ADRs are progressing in parallel without a shared Level-1 boundary contract.

Before restructuring `main` and graduating Nexus Bridge and cloud services, how should Nexus SDV define its top-level system boundaries, cross-system wire and schema contracts, and vehicle-to-cloud service discovery model without locking in low-level protocols prematurely?

- **In Scope:** C4 Level-1 boundaries (`sdv/`, `cloud/`, `sdk/`, `proto/`, and external companion systems), canonical NATS subject taxonomy, schema source-of-truth rules, vehicle-to-cloud discovery and routing ownership, and Phase 4 update boundary reservation.
- **Out of Scope / Non-Goals:** Internal cloud security, PKI hierarchy, and ingress topology (ADR-0004); onboard Nexus Bridge process split, IPC, and SELinux domains (ADR-0005); discovery wire protocol, lease storage, routing thresholds, and Rust SDK traits (follow-up Phase 2/3 ADR); hardware key attestation and update payload formats (Phase 4).

## Decision Drivers

- **Location-transparent "Virtual ECU" model:** Moving a service between vehicle and cloud, or running tiered onboard and cloud instances side by side, must not require modifying onboard client code.
- **Thin, auditable Nexus Bridge:** Keep the vehicle-to-cloud boundary component focused on transport proxying and health signaling rather than application routing or A/B logic.
- **Fail-closed, dual-control security:** Every cross-boundary channel requires authorization on both the vehicle (signed AAOS policy) and the cloud (per-VIN NATS ACLs), with zero Google Cloud identities on vehicles.
- **Zero schema or subject drift:** Maintain one schema source of truth (`/proto/`) and one collision-free NATS subject hierarchy across vehicle and cloud.
- **Non-safety-critical (QM) cloud boundary:** Cloud-offloaded and tiered functions apply only to latency-tolerant, non-safety-critical workloads; safety-critical behavior must remain self-contained onboard.
- **Works on released Android 17:** Deliver all capabilities on current AAOS SDV (Android 17) without depending on future Android OS changes.

## Decision Outcome

Chosen option: **Policy-Gated Dynamic Discovery with Thin Bridge and Separated Routing**, paired with `/proto/` as the sole schema source of truth and `<domain>.<vin>.<name>` as the canonical NATS subject taxonomy.
This enables dynamic onboarding, location transparency, tiered local/cloud fallback, and A/B cohorts on released Android 17 without hardcoding NATS ACLs, while keeping Nexus Bridge small and deferring protocol internals to a follow-up ADR.

## Considered Options

### 1. Policy-Gated Dynamic Discovery with Thin Bridge and Separated Routing (Chosen)

#### Level-1 System Boundaries

| Domain | Owns | Boundary Rule |
| :--- | :--- | :--- |
| **`sdv/` (Onboard Vehicle)** | Nexus Bridge APEX (`nexus-bridge`, `connectivity-agent`, `nats-server` leaf, `telemetry-client`) | One mTLS NATS leaf per VIN; interacts with AAOS SDV (`sdv_comms`, Telemetry Service, `AuthzPolicy`); never embeds GCP SDKs or Google identities. |
| **`cloud/` (Nexus Cloud on GCP)** | Enrollment/PKI (`factory-helper`, `registration`, `vin-registry`), auth (`Keycloak`, `auth-callout`), `NATS` hub, telemetry ingest (`nats-bigtable-connector` to Bigtable), `fleet-ui`, and `nexus-registry` (Phase 3) | Enforces per-VIN isolation and least-privilege GCP IAM; Bigtable remains the core telemetry write backbone. |
| **`sdk/` (`sdk/rust/`, Phase 3)** | Unified cloud Rust SDK mirroring onboard AAOS SDV traits | Gives feature developers one programming model across vehicle and cloud; non-Rust external workloads integrate via `proto/` contracts. |
| **`proto/` (Wire Contracts)** | Canonical Protobuf and VSIDL wire definitions | Sole cross-system schema dependency; zero duplicated `.proto` files in `sdv/`, `cloud/`, `sdk/`, or `iac/` (enforced in CI). |
| **External Companion Systems** | Metrics Configuration Generator (MCG, `aaos-sdv-telemetry-mcg`, Phase 4), BigQuery / Data Agents (Phase 5 analytics), OEM B2B / mobile / agent consumers | Outside Nexus core; integrate through `proto/` contracts, Bigtable/BigQuery boundaries, or scoped cloud APIs. |

```mermaid
flowchart LR
    subgraph Vehicle["Vehicle (AAOS SDV)"]
        Apps["AAOS SDV Bundles and Telemetry"]
        Bridge["Nexus Bridge APEX (sdv/)"]
    end
    subgraph Cloud["Nexus Cloud (cloud/ on GCP)"]
        Hub["NATS Hub and Auth Callout"]
        Reg["Cloud Service Registry (Control Plane)"]
        Pipe["Telemetry Ingest, Bigtable, FleetView"]
        Svc["Cloud Services (sdk/rust/)"]
    end
    Ext["External Tools (MCG, BigQuery, B2B APIs)"]

    Apps <--> Bridge
    Bridge <-->|"mTLS Leaf (domain.vin.name)"| Hub
    Hub <--> Reg
    Hub --> Pipe
    Hub <--> Svc
    Pipe --> Ext
    Svc <--> Ext
```

#### Canonical NATS Subject Taxonomy & Schema Rules

All cross-boundary traffic uses **`<domain>.<vin>.<name>`** (domain first, VIN second) so user topics cannot collide with platform control subjects, vehicles stay isolated to their own VIN, and cloud services can subscribe per topic across fleets:

- **`telemetry.<vin>.*`** — Role-gated platform telemetry stream feeding Bigtable and FleetView directly, independent of `nexus-registry` so Phase 2 observability works before Phase 3 discovery lands.
- **`pubsub.<vin>.<topic>`** and **`rpc.<vin>.<channel>`** — Dynamically granted application pub/sub and bidirectional RPC channels bridging AAOS SDV bundles and cloud services.
- **`registry.<vin>.>`** — Control-plane channel for vehicle offer announcements and cloud grant/policy updates.
- **`update.<vin>.*`** *(Reserved for Phase 4)* — Cloud-to-vehicle software and telemetry configuration updates (protocol and target artifact deferred to later ADR).

Cross-boundary payloads use typed Protobuf/VSIDL schemas from `/proto/` with additive, backwards-compatible evolution because vehicles and cloud services upgrade independently. 
CI validates VSIDL-to-Protobuf consistency before deployment.

#### Discovery (Control Plane) vs. Runtime Routing (Data Plane)

- **Discovery and grants (Control Plane):** Owned on the cloud by a dedicated **`cloud/nexus-registry`** service (catalog, leases, per-VIN and cohort grants) enforced by **`cloud/auth-callout`**. On the vehicle, AAOS SDV (`sdv_sd_agent`) owns local discovery while the Bridge APEX's `connectivity-agent` syncs allowed offers and cloud grants on `registry.<vin>.>`. A channel opens only when both the signed onboard AAOS policy and cloud registry allow it.
- **Runtime routing (Data Plane):**
  - *Cloud-only services and A/B cohorts:* Nexus Bridge registers as a thin local proxy on `sdv_comms` for granted cloud endpoints so onboard clients remain unchanged. A/B version splitting and traffic shadowing execute on the cloud side behind stable `pubsub.<vin>.<topic>` / `rpc.<vin>.<channel>` subjects, avoiding onboard complexity and vehicle reconnect churn.
  - *Tiered workloads (small onboard + large cloud with offline fallback):* Kept **out of Nexus Bridge core**. On Android 17, an optional separate onboard routing bundle exposes the logical interface to unmodified clients and routes to Nexus Bridge when online or to the local fallback service when offline. If a future Android release adds native multi-provider failover in `sdv_comms`, that routing bundle can be retired without changing clients or cloud contracts.
- **Deferred to downstream ADRs:** Discovery wire protocol, lease/KV storage, routing policies, and `sdk/rust/` APIs are deferred to a later ADR; onboard process/IPC/SELinux layout stays in ADR-0005.

**Pros**

- Delivers location transparency, dynamic service onboarding, cloud-side A/B cohorts, and a clean path to tiered offline fallback without hardcoding NATS ACLs.
- Keeps Nexus Bridge minimal and auditable at the vehicle-to-internet boundary.
- Decouples Phase 2 telemetry (`telemetry.<vin>.*` to Bigtable) from Phase 3 discovery (`nexus-registry`).
- Aligns `ADR-0004` (cloud) and `ADR-0005` (onboard) on one subject taxonomy and schema source while leaving protocol design open for a follow-up ADR.

**Cons**

- Introduces an additional cloud control-plane service (`nexus-registry`) in Phase 3.
- Adding a new bridged message or RPC type on Android 17 requires regenerating and updating Nexus Bridge's typed channel policy in CI, and tiered local/cloud fallback requires an optional separate onboard routing bundle rather than built-in OS failover.

### 2. Static Declarative Routing

All cross-boundary topics, RPC channels, and per-VIN NATS ACLs are declared statically in Terraform/Helm and onboard policy files at build and deployment time. No cloud service registry exists.

**Pros**

- Minimal runtime footprint with no registry service to operate.
- Every cross-boundary channel is statically auditable in Git before deployment.

**Cons**

- Adding any new vehicle or cloud feature requires modifying central platform configs and redeploying infrastructure, blocking the self-service "Virtual ECU" developer loop.
- Does not support dynamic per-VIN cohort grants, runtime cloud-service discovery, or A/B rollouts without custom tooling.

### 3. Full Unfiltered Mesh Mirroring

Automatically mirror the entire onboard AAOS SDV service catalog into NATS so cloud workloads can discover and invoke any vehicle topic or RPC by default.

**Pros**

- Requires no explicit export policy or bilateral grant negotiation per service.

**Cons**

- Violates least privilege by exposing internal vehicle signals to the cloud by default.
- Generates high fleet-wide control-plane chatter and conflicts with AAOS SDV's deny-by-default `AuthzPolicy` model.

## Consequences

- **Positive:**
  - Locks one C4 Level-1 contract across `sdv/`, `cloud/`, `sdk/`, and `proto/`, unblocking Phase 1 `/proto/` consolidation and Phase 2/3 parallel development.
  - Preserves zero-client-change migration between vehicle and cloud and clean cloud-side A/B testing without bloating Nexus Bridge.
  - Works end-to-end on released Android 17 without depending on future OS features, while keeping a clean upgrade path if future AAOS releases add native cloud-export annotations or multi-provider failover.
- **Negative / Trade-offs:**
  - On Android 17, keeping typed contracts with zero client changes means generating Nexus Bridge's allowed channel policies at build time (requiring a Bridge policy update when new message types are introduced), rather than wrapping payloads in an untyped envelope that forces vehicle clients to unwrap cloud messages and bypasses AAOS VSIDL type checking.
  - Live grant changes for already-connected vehicles require either short-lived NATS JWTs or a controlled reconnect because `auth-callout` evaluates permissions at connect time.
- **Risks and Mitigations:**
  - **Risk:** Cloud services using VIN wildcards (`pubsub.*.<topic>`) to scale across fleets widen blast radius if a service is compromised.
    **Mitigation:** Authorize every cloud service in `nexus-registry` and `auth-callout` by verified workload identity per registered topic, and isolate environments or tenants via separate NATS accounts.
  - **Risk:** Cellular latency or connectivity drops impair vehicle functions offloaded to the cloud.
    **Mitigation:** Restrict cloud offloading and tiered routing to non-safety-critical (QM), latency-tolerant workloads; safety-critical functions must remain self-contained onboard.
  - **Risk:** Schema drift between onboard VSIDL and cloud `.proto` definitions causes silent runtime decode failures.
    **Mitigation:** Enforce `/proto/` as the sole schema source with additive-only evolution and pre-deployment CI compatibility checks.

## References

- [ADR-0001: Repository Governance, Language Policy, and Graduation Model](0001-repository-governance-and-language-policy.md)
- [ADR-0003: Target AAOS SDV Only for Onboard Vehicle Integration](0003-vehicle-os-target-matrix.md)
- [ADR Authoring Template](template.md)
- [The C4 Model for Visualising Software Architecture](https://c4model.com/)
