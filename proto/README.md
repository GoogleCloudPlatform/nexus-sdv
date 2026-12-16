# Protobuf Definitions

The message schemas of Nexus. Each schema has one file in this directory. No component keeps a
copy: a component reads the file from here at build time, and the NATS-BigTable connector chart
gets its files at deploy time (the deploy pipelines copy them into
`iac/helm/nats-bigtable-connector/files/`).

| File | Message | Subject | Writer | Reader |
|---|---|---|---|---|
| `telemetry.proto` | `telemetry.TelemetryMessage` | `telemetry.<vin>`, `pubsub.<vin>.<topic>` | Go and Python test clients (`iac/operating/clients/`), AAOS Nexus Bridge (`pubsub.`) | NATS-BigTable connector, `nexus-pubsub-consumer` |
| `metrics_report.proto` | `google.sdv.telemetry.MetricsReport` | `telemetry-aaos-sdv.<vin>` (`telemetry-generic.<vin>` from earlier senders) | `nexus-telemetry-client`, Go test client | NATS-BigTable connector |
| `vehicle_telemetry.proto` | `com.android.sdv.telemetry.VehicleTelemetryData` | in `MetricsReport.report_data` | as `metrics_report.proto` | NATS-BigTable connector |
| `nexus_agent_discovery.proto` | `nexus.discovery.Discovery` (gRPC) | none, gRPC in the vehicle | `nexus-connectivity-agent` (server) | no client in the repository |

<!-- nexus_agent_discovery.proto comes to GoogleCloudPlatform/nexus-sdv main only with the implementation of ADR-0005. Remove its row in a separate pull request on that repository. -->
