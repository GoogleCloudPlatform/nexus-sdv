# AGENTS.md

Nexus SDV is an open-source reference platform for connected vehicles. It connects
in-vehicle software (Android Automotive OS, AAOS) with Google Cloud through NATS, protobuf
messages and BigTable. For the architecture and the operation of a
platform, refer to [`docs/`](docs/).

## Build and test

| Component | Directory | Build | Test |
|---|---|---|---|
| Auth callout (Go) | `cloud/auth-callout/` | `make build` | `make test` |
| VIN registry (Go) | `cloud/vin-registry/` | `go build ./...` | `go test ./...` |
| Registration server (Rust) | `cloud/registration/server/` | `cargo build` | `cargo test` |
| Factory helper (Rust) | `cloud/factory-helper/` | `cargo build` | `cargo test` |
| nexus-registry (Rust) | `cloud/nexus-registry/` | `cargo build` | `cargo test` |
| nexus-pubsub-consumer (Rust) | `cloud/nexus-pubsub-consumer/` | `cargo build` | `cargo test` |
| FleetView (Next.js) | `cloud/fleet-ui/` | `npm run build` | `npm run lint`, `npm run test` |
| Go client | `iac/operating/clients/vehicle-client/` | `go build ./...` (`make build` also gets certificates from Google Cloud) | `go test ./...` |
| Python clients | `iac/operating/clients/python/` | `uv sync` | `python3 -m unittest discover -s tests` |
| Trip analyzer (Python) | `samples/trip-analyzer/` | `make install` | `make test`, `make lint` |
| Infrastructure | `iac/terraform/` | `terraform init`, `terraform plan` | `terraform validate` |
| AAOS components | `sdv/` | Refer to [`sdv/AGENTS.md`](sdv/AGENTS.md) | |

## Rules

- The schemas are in `proto/`. After a change to a `.proto` file, enter `make proto` in
  each service that uses it. Commit the code that `make proto` makes.
- Read the environment file of the platform (`iac/bootstrapping/.bootstrap_env`, made by
  `iac/bootstrapping/tools/create-bootstrap-env.sh`) before you write a Kubernetes manifest.
  It sets `ARCH`. The charts use `arm64` as the default value.
- Use Cloud Build (`iac/cloudbuild/`) for build, deployment and tests of a platform.
- Find the path of `gcloud` with `command -v gcloud`. Do not commit a personal path.
- Do not commit certificates, keys or tokens. `make certs` and `make downloadcerts` get
  certificates from Secret Manager into `certificates/`, which Git ignores.
- Commits and pull requests obey
  [ADR-0001](https://github.com/GoogleCloudPlatform/nexus-sdv/blob/main/docs/adr/0001-repository-governance-and-language-policy.md):
  Conventional Commits, pull requests with one purpose.

## Skills

The plugin `nexus-sdv` in [`.agents/plugins/nexus-sdv/skills/`](.agents/plugins/nexus-sdv/skills/)
has the procedures to install, operate and remove a platform. Each `SKILL.md` file is plain
Markdown. If your agent does not find the skills, give it the path of the `SKILL.md` file.
