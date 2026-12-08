# ADR-0003: Target AAOS SDV Only for Onboard Vehicle Integration

| Field | Value |
| :--- | :--- |
| **Status** | Proposed |
| **Date** | 2026-12-08 |
| **Deciders** | @timkl7, @fhaubner, @Karsten1987, @danielelhsvaltech |
| **Related** | [ADR-0001](0001-repository-governance-and-language-policy.md), [ADR-0002](0002-e2e-system-boundaries-and-wire-contracts.md), PR #90 |

## Context and Problem Statement

[ADR-0001](0001-repository-governance-and-language-policy.md) locked the top-level repository layout for `GoogleCloudPlatform/nexus-sdv` but deferred the onboard root directory (`sdv/` versus `aaos/{core,sdv,ivi}`) until the project decided which Android Automotive OS (AAOS) targets to maintain.

Should Nexus SDV support both AAOS SDV and standalone AAOS In-Vehicle Infotainment (IVI, Android 16+ without an SDV Core VM), or scope first-party onboard support to AAOS SDV only?

- **In Scope:** First-party onboard OS target matrix, top-level onboard directory (`sdv/` versus `aaos/`), multi-VM AAOS SDV + IVI boundary, transport-core portability seam, and retirement of `aaos/nexus-vhal-example/`.
- **Out of Scope / Non-Goals:** Internal Nexus Bridge process split, SELinux domain rules, and APEX packaging (ADR-0005); vehicle-to-cloud NATS subjects and service discovery scope ([ADR-0002](0002-e2e-system-boundaries-and-wire-contracts.md)); third-party OEM adapters built outside this repository.

## Decision Drivers

- **Vertical alignment with AAOS SDV:** Focus engineering effort on native AAOS SDV capabilities rather than maintaining parallel VHAL integration layers.
- **One vehicle identity and mTLS link per VIN:** Keep vehicle private keys and the NATS leaf link isolated inside one trusted onboard domain instead of exposing credentials to the IVI VM where third-party apps run.
- **Bounded build, test, and security matrix:** Avoid maintaining separate Android Soong builds, APEX pipelines, Cuttlefish test images, and SELinux policy sets for two distinct OS profiles.
- **Portable transport core:** Keep vehicle identity bootstrap and NATS leaf management decoupled from AAOS SDV APIs so the connectivity layer remains host-testable and reusable if an external adopter bridges another OS later.

## Decision Outcome

Chosen option: **Target AAOS SDV Only (`sdv/`)**, because focusing first-party onboard code on AAOS SDV eliminates duplicate Android build, VHAL adapter, and SELinux maintenance while preserving one trusted mTLS leaf link per vehicle. In multi-VM vehicles that also run AAOS IVI, IVI workloads reach the cloud through Android's SDV Gateway (`ISdvGateway`) into the SDV Core VM rather than running a second Nexus stack on IVI.

## Considered Options

### 1. Target AAOS SDV Only (`sdv/`) (Chosen)

Adopt **`sdv/`** as the top-level onboard directory and scope first-party onboard support to **AAOS SDV** (Android 17+). 
Standalone AAOS IVI (Android 16+ without SDV Core) is out of scope, and the unprivileged Kotlin VHAL prototype APK (`aaos/nexus-vhal-example/`) remains retired.

In multi-VM vehicles running both AAOS SDV Core and AAOS IVI, Nexus Bridge runs inside the SDV Core VM only.
IVI applications and VHAL telemetry cross the VM boundary through Android's SDV Gateway (`ISdvGateway`) or the AAOS SDV Telemetry service, keeping vehicle credentials and the mTLS NATS leaf link isolated from the IVI environment.

```mermaid
flowchart LR
    subgraph vehicle["Vehicle"]
        IVI["AAOS IVI VM (Apps and VHAL)"] -->|"ISdvGateway / SDV Telemetry"| Bridge["Nexus Bridge (AAOS SDV Core VM)"]
        Bundles["AAOS SDV Service Bundles"] <-->|sdv_comms| Bridge
        Bridge <-->|"Local IPC"| Core["Connectivity Agent and NATS Leaf"]
    end
    Core <-->|"mTLS Leaf Link (1 per VIN)"| Cloud["Nexus SDV Cloud (NATS Hub)"]
```

Within `sdv/`, `connectivity-agent` and the embedded `nats-server` leaf stay decoupled from `sdv_comms` behind a local IPC boundary (labeled Unix domain sockets or an access-controlled local channel, never an unauthenticated loopback TCP port reachable by arbitrary processes).
Keeping this transport core free of AAOS SDV coupling allows unit and integration testing on standard Linux hosts without an AOSP build and leaves a clean boundary if a future ADR adds another OS profile.

**Pros**

- Locks `sdv/` as the canonical onboard directory, resolving the placeholder in [ADR-0001](0001-repository-governance-and-language-policy.md) and matching ADR-0005.
- Maintains one Android Soong build, one APEX packaging path, one SELinux policy set, and one Cuttlefish verification target.
- Preserves one mTLS leaf link and vehicle identity per VIN without placing keys or NATS clients in the higher-risk IVI VM.
- Avoids writing and maintaining a custom VHAL-to-Protobuf bridge and schema mapping outside AAOS SDV's native telemetry stack.

**Cons**

- OEMs and demos running standalone Android 16+ AAOS IVI images without an SDV Core VM cannot deploy first-party Nexus onboard binaries out of the box.
- Adding standalone IVI support later requires a new ADR plus a dedicated VHAL adapter, APEX, and `aosp_car` SELinux policy.

### 2. Dual Onboard Target: AAOS SDV Core and Standalone AAOS IVI (`aaos/{core,sdv,ivi}`)

Adopt `aaos/` with three subdirectories: a profile-agnostic `aaos/core/` transport crate (`min_sdk_version: 35`), an `aaos/sdv/` profile for headless AAOS SDV Core, and an `aaos/ivi/` profile containing a privileged native Rust VHAL (`IVehicle` V4) bridge daemon packaged in its own APEX with `aosp_car` SELinux policy.
The unprivileged Kotlin `nexus-vhal-example` APK is still retired in favor of the native Rust daemon communicating over a labeled Unix domain socket so third-party IVI apps holding `INTERNET` permission cannot access local NATS traffic.

```mermaid
flowchart LR
    subgraph sdv_vm["Profile A: AAOS SDV Core"]
        SdvApps["SDV Bundles and Telemetry"] <--> SdvBridge["aaos/sdv/ Bridge"]
        SdvBridge <--> CoreA["aaos/core/ Agent and NATS Leaf"]
    end
    subgraph ivi_vm["Profile B: Standalone AAOS IVI (Android 16+)"]
        Vhal["VHAL (IVehicle V4)"] <--> IviBridge["aaos/ivi/ Rust VHAL Bridge"]
        IviBridge <-->|"Unix Socket + SELinux"| CoreB["aaos/core/ Agent and NATS Leaf"]
    end
    CoreA <-->|"mTLS Leaf Link"| Cloud["Nexus SDV Cloud (NATS Hub)"]
    CoreB <-->|"mTLS Leaf Link"| Cloud
```

**Pros**

- Enables onboard deployment on existing Android 16+ IVI targets that do not yet run AAOS SDV Core.
- Reuses `aaos/core/` identity and NATS leaf supervision across both OS profiles.

**Cons**

- Doubles the onboard maintenance surface: two APEX builds, two SELinux policy sets, two Cuttlefish CI targets, and a custom VHAL telemetry mapper.
- Introduces vehicle credentials and outbound NATS connectivity into the IVI VM, which runs third-party infotainment apps and carries a larger attack surface than headless SDV Core.
- Diverts Phase 2–3 engineering effort away from AAOS SDV Nexus Bridge graduation, federated service discovery, and closed-loop updates.

## Consequences

- **Positive:**
  - Resolves [ADR-0001](0001-repository-governance-and-language-policy.md)'s deferred directory decision: onboard code graduates under `sdv/`.
  - Keeps Phase 2 CI, SELinux auditing, and Cuttlefish validation focused on one target OS profile.
  - Ensures IVI-originated signals in multi-VM vehicles flow through AAOS SDV's controlled gateway rather than bypassing it with a second cloud connection.
- **Negative / Trade-offs:**
  - Standalone AAOS IVI environments without SDV Core are not supported as a first-party target and must either use host simulators (`samples/`) for cloud demos or provide an external adapter conforming to `proto/` and the mTLS/NATS wire contract.
- **Risks and Mitigations:**
  - **Risk:** An OEM partner requests standalone Android 16+ IVI support before adopting AAOS SDV.
    **Mitigation:** Keep `connectivity-agent` and the NATS leaf decoupled from `sdv_comms` inside `sdv/` so an external or future ADR IVI adapter can reuse the transport core without refactoring cloud contracts, enforcing labeled Unix domain sockets if IVI support is ever added.
  - **Risk:** Contributors re-introduce unprivileged IVI clients or direct loopback TCP shortcuts for quick demos.
    **Mitigation:** Keep `aaos/nexus-vhal-example/` retired and require ADR review before adding any new onboard OS profile or local transport listener.

## References

- [ADR-0001: Repository Governance, Language Policy, and Graduation Model](0001-repository-governance-and-language-policy.md)
- [ADR-0002: Define End-to-End System Boundaries, Wire Contracts, and Discovery Scope](0002-e2e-system-boundaries-and-wire-contracts.md)
- [ADR Authoring Template](template.md)
