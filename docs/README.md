# Nexus SDV Documentation

## Official Online Documentation (Recommended)

For the best experience, including a global search, streamlined navigation, and styled callouts, please visit our official documentation portal:

**[docs.nexus-sdv.io](https://docs.nexus-sdv.io)**

| Documentation Home | Deployment Guide |
| :--- | :--- |
| ![Online Documentation Home](assets/portal/docs-home.png) | ![Online Documentation Deployment](assets/portal/docs-deploy.png) |

> **Note on rendering:** the portal pages use Astro/Starlight syntax
> (`:::tip`, `<Tabs>`). These render as styled components at
> [docs.nexus-sdv.io](https://docs.nexus-sdv.io); on GitHub they show as plain
> text — which is why the canonical guides live there, not as flat `.md` files.

## In this repository

| Path | What it is |
| :--- | :--- |
| [`site/`](site/) | The portal source — a Starlight (Astro) site whose `src/content/docs/` holds every guide. This is the canonical home for user-facing documentation. |
| [`ARCHITECTURE.md`](ARCHITECTURE.md) | The canonical architecture document: pillars, high-level design, onboarding, the telemetry path, components and NATS subjects. |
| [`OPERATIONS.md`](OPERATIONS.md) | The operations runbook: health checks, operating tooling, certificate and Keycloak management, test clients, teardown and troubleshooting. |

## Repository meta

| File | Purpose |
| :--- | :--- |
| [`changelog.md`](changelog.md) | Version history and release notes. |
| [`CONTRIBUTING.md`](../CONTRIBUTING.md) | How to contribute. |
| [`CODE_OF_CONDUCT.md`](../CODE_OF_CONDUCT.md) | Community standards. |
| [`../SECURITY.md`](../SECURITY.md) | Security policy: vulnerability reporting, supported versions and secure deployment. |

## Assets

`assets/` holds the figures of `ARCHITECTURE.md` (`architecture/`) and the portal screenshots (`portal/`).
