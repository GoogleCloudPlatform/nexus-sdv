#!/bin/bash
# Copyright (c) 2026 Valtech Mobility, All Rights Reserved.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#         http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# ==============================================================================
# Nexus SDV Bootstrapping — Shared Secret Library
#
# Sourced by all bootstrap and teardown scripts to avoid code duplication.
# ==============================================================================

add_secret() {
    local secret_name="$1"
    local secret_value="$2"
    local create_output
    create_output=$(gcloud secrets create "$secret_name" --labels="nexussdvenv=${ENV}" --replication-policy="automatic" --project="$GCP_PROJECT_ID" 2>&1) || {
        # This block runs ONLY if gcloud exits non-zero (creation failed)

        if ! echo "$create_output" | grep -q "already exists"; then
            # Error is NOT "already exists" → real problem (permissions, quota, etc.)
            log_error "Failed to create secret $secret_name: $create_output"
            return 1
        fi
        # Error IS "already exists" — check if it already has at least one version.
        # If so, skip writing to preserve existing values (e.g. passwords already
        # committed to a database like Keycloak's SQL DB).
        local version_count
        version_count=$(gcloud secrets versions list "$secret_name" --project="$GCP_PROJECT_ID" \
            --filter="state=enabled" --format="value(name)" 2>/dev/null | wc -l)
        if [[ "$version_count" -gt 0 ]]; then
            log_info "Secret $secret_name already has $version_count version(s) — skipping to preserve existing value."
            return 0
        fi
    }
    if [[ -z "$secret_value" ]]; then
        # gcloud rejects empty payloads, but the secret must exist with at least one
        # version so Cloud Build availableSecrets can resolve it. Store a sentinel so
        # the secret is accessible; the feature relying on it will be disabled until
        # the value is updated manually in Secret Manager.
        log_warn "Secret $secret_name has no value — storing sentinel 'UNSET'. Update it in Secret Manager to enable the feature."
        echo -n "UNSET" | gcloud secrets versions add "$secret_name" --data-file=- --project="$GCP_PROJECT_ID" --quiet
        return 0
    fi
    echo -n "$secret_value" | gcloud secrets versions add "$secret_name" --data-file=- --project="$GCP_PROJECT_ID" --quiet
}

configure_secrets() {
    add_secret "KEYCLOAK_GCP_SERVICE_ACCOUNT" "keycloak-gsa@${GCP_PROJECT_ID}.iam.gserviceaccount.com"
    add_secret "BIGTABLE_CONNECTOR_GCP_SERVICE_ACCOUNT" "bigtable-connector@${GCP_PROJECT_ID}.iam.gserviceaccount.com"
    add_secret "FLEET_UI_GCP_SERVICE_ACCOUNT" "fleet-ui-gsa@${GCP_PROJECT_ID}.iam.gserviceaccount.com"
    add_secret "VIN_REGISTRY_GCP_SERVICE_ACCOUNT" "vin-registry-gsa@${GCP_PROJECT_ID}.iam.gserviceaccount.com"
    add_secret "EXTERNAL_SECRETS_OPERATOR_GCP_SERVICE_ACCOUNT" "external-secrets-gsa@${GCP_PROJECT_ID}.iam.gserviceaccount.com"
    add_secret "KEYCLOAK_DB_PASSWORD" "${KEYCLOAK_DB_PASSWORD}"
    add_secret "KEYCLOAK_ADMIN_PASSWORD" "$(openssl rand -base64 32)"
    # NATS credentials:
    # - NATS_SERVER_USER/PASSWORD: Main admin user with full NATS access (publish, subscribe, admin)
    # - NATS_AUTH_CALLOUT_PASSWORD: Service user for nats-auth-callout pod (basic auth, bypasses JWT)
    # - NATS_CONNECTOR_PASSWORD: Restricted user "connector" with read-only access to telemetry topics only (principle of least privilege)
    add_secret "NATS_SERVER_USER" "nats-user"
    add_secret "NATS_SERVER_PASSWORD" "$(openssl rand -hex 32)"
    add_secret "NATS_AUTH_CALLOUT_PASSWORD" "$(openssl rand -hex 32)"
    add_secret "NATS_CONNECTOR_PASSWORD" "$(openssl rand -hex 32)"
    # Increment 2.2: the auth-callout reads per-vehicle grants as grant-reader; the registry
    # (and, until it exists, the operator writing grants by hand) is nexus-registry.
    add_secret "NATS_GRANT_READER_PASSWORD" "$(openssl rand -hex 32)"
    add_secret "NATS_REGISTRY_PASSWORD" "$(openssl rand -hex 32)"
    add_secret "KEYCLOAK_INSTANCE_CON_SQL_PROXY" "${GCP_PROJECT_ID}:${GCP_REGION}:cloud-sql-${ENV}"
    add_secret "IMAGE_REPO" "${GCP_REGION}-docker.pkg.dev/${GCP_PROJECT_ID}/artifact-registry"

    NKEY_OUT=$(nk -gen account -pubout)
    add_secret "JWT_ACC_SIGNING_KEY" "$(echo "$NKEY_OUT" | sed -n '1p')"
    add_secret "NATS_AUTH_CALLOUT_NKEY_PUB" "$(echo "$NKEY_OUT" | sed -n '2p')"

    # --- b) Global Context & Build Variables (NEU) ---
    log_info "Storing Global Context Variables..."
    add_secret "DEPLOY_MODE" "$DEPLOY_MODE"

    if [ "$DEPLOY_MODE" == "cloudbuild" ]; then
        add_secret "GCP_PROJECT_ID" "$GCP_PROJECT_ID"
        add_secret "GCP_REGION" "$GCP_REGION"
        add_secret "ENV" "$ENV"
        add_secret "PKI_STRATEGY" "$PKI_STRATEGY"

        # GKE Context
        add_secret "GKE_CLUSTER_NAME" "${ENV}-gke"
    fi

    # WEBCLIENT_DB_PASSWORD is managed by Terraform (sql.tf) alongside the
    # webclient SQL user — do not set it here to avoid a mismatch.
    add_secret "NEXTAUTH_SECRET" "$(openssl rand -hex 32)"
    # NEXTAUTH_URL is always stored so the deploy-data-web-client step can resolve it in
    # secretEnv regardless of PKI strategy. For remote PKI the update-nextauth-url Cloud Build
    # step overwrites this with the real https://fleetview.<BASE_DOMAIN> URL.
    add_secret "NEXTAUTH_URL" "${NEXTAUTH_URL:-http://localhost:3000}"
    # KEYCLOAK_CLIENT_ID_WEB_CLIENT, KEYCLOAK_CLIENT_SECRET_WEB_CLIENT, and KEYCLOAK_ISSUER
    # are created by deploy-keycloak.yaml after Keycloak is deployed and the issuer URL is known.
    add_secret "NEXT_PUBLIC_GOOGLE_MAPS_API_KEY" "${NEXT_PUBLIC_GOOGLE_MAPS_API_KEY}"
    add_secret "NEXT_PUBLIC_GOOGLE_MAPS_MAP_ID" "${NEXT_PUBLIC_GOOGLE_MAPS_MAP_ID}"

    # --- c) DNS, BASE_DOMAIN & PKI Configuration ---
    # BASE_DOMAIN and FLEETVIEW_HOSTNAME are always stored so Cloud Build steps
    # that declare them in secretEnv can resolve them regardless of PKI strategy.
    # For local PKI they are empty strings; the steps that use them guard on
    # PKI_STRATEGY first and skip any remote-only logic.
    # Credential lifetimes. The effective default is stored rather than an empty
    # string: Secret Manager rejects empty values, and a platform should be able
    # to say what its certificates are set to without consulting the source.
    add_secret "OPERATIONAL_CERT_VALIDITY" "${OPERATIONAL_CERT_VALIDITY:-90d}"
    add_secret "FACTORY_HELPER_CERT_VALIDITY_DAYS" "${FACTORY_HELPER_CERT_VALIDITY_DAYS:-730}"

    add_secret "BASE_DOMAIN" "${BASE_DOMAIN:-local}"
    add_secret "FLEETVIEW_HOSTNAME" "${FLEETVIEW_HOSTNAME:-fleetview}"

    if [ "$PKI_STRATEGY" == "remote" ]; then

        # Store CA pool names and CA names in Secret Manager for workflows to use
        SERVER_CA_POOL_NAME="${EXISTING_SERVER_CA_POOL:-$CREATED_SERVER_CA_POOL}"
        FACTORY_CA_POOL_NAME="${EXISTING_FACTORY_CA_POOL:-$CREATED_FACTORY_CA_POOL}"
        SERVER_CA_NAME="${EXISTING_SERVER_CA:-server-ca}"
        FACTORY_CA_NAME="${EXISTING_FACTORY_CA:-factory-ca}"

        add_secret "SERVER_CA_POOL" "$SERVER_CA_POOL_NAME"
        add_secret "FACTORY_CA_POOL" "$FACTORY_CA_POOL_NAME"
        add_secret "SERVER_CA" "$SERVER_CA_NAME"
        add_secret "FACTORY_CA" "$FACTORY_CA_NAME"

        # Store hostnames (remote-specific — require a real domain)
        add_secret "KEYCLOAK_HOSTNAME" "$KEYCLOAK_HOSTNAME"
        add_secret "NATS_HOSTNAME" "$NATS_HOSTNAME"
        add_secret "REGISTRATION_HOSTNAME" "$REGISTRATION_HOSTNAME"


        log_info "Stored PKI configuration in Secret Manager:"
        log_info "  SERVER_CA_POOL: $SERVER_CA_POOL_NAME"
        log_info "  SERVER_CA: $SERVER_CA_NAME"
        log_info "  FACTORY_CA_POOL: $FACTORY_CA_POOL_NAME"
        log_info "  FACTORY_CA: $FACTORY_CA_NAME"

        log_info "Checking Cloud DNS configuration..."
        cd iac/terraform
        NAME_SERVERS=$(terraform output -json name_servers | jq -r '.[]')
        cd ../..

        if [ -n "$NAME_SERVERS" ]; then
            log_info "Cloud DNS Zone '${BASE_DOMAIN}' is managed by Terraform."
            log_warn ">>> ACTION REQUIRED: Update your Domain Registrar with these Nameservers: <<<"
            log_info "$NAME_SERVERS"
            log_warn ">>> -------------------------------------------------------------------- <<<"
        fi
    fi
}


generate_local_ca() {
    local ca_name="$1"
    local common_name="$2"
    local pki_dir="$3"
    local template_file="iac/bootstrapping/templates/openssl_ca.conf.tpl"
    local ca_dir="$pki_dir/$ca_name"
    local conf_file="$ca_dir/ca.conf"

    sed "s/%%COMMON_NAME%%/$common_name/" "$template_file" > "$conf_file"

    openssl req -x509 -newkey rsa:4096 -days 3650 -nodes \
        -keyout "$ca_dir/ca.key.pem" -out "$ca_dir/ca.crt.pem" \
        -config "$conf_file"
}

generate_local_server_cert() {
    local service_name="$1"
    local sans="$2"
    local pki_dir="$3"
    local template_file="iac/bootstrapping/templates/openssl_server.ext.tpl"
    local server_ca_dir="$pki_dir/server-ca"
    local service_dir="$server_ca_dir/$service_name"
    local ext_file="$service_dir/$service_name.ext"

    sed "s/%%SANS%%/$sans/" "$template_file" > "$ext_file"

    openssl req -new -newkey rsa:2048 -nodes \
        -keyout "$service_dir/$service_name.key.pem" \
        -out "$service_dir/$service_name.csr.pem" -subj "/CN=127.0.0.1"

    openssl x509 -req -days 730 -in "$service_dir/$service_name.csr.pem" \
        -CA "$server_ca_dir/ca.crt.pem" -CAkey "$server_ca_dir/ca.key.pem" -CAcreateserial \
        -out "$service_dir/$service_name.crt.pem" \
        -extfile "$ext_file"
}

download_remote_ca() {
    local ca_type="$1"
    local existing_ca="$2"
    local existing_ca_pool="$3"
    local created_ca_pool="$4"
    local pki_dir="$5"

    if [ -n "$existing_ca" ]; then
        log_info "Using existing $ca_type CA: $existing_ca from pool $existing_ca_pool"
        gcloud privateca roots describe "$existing_ca" \
            --pool="$existing_ca_pool" \
            --location="$GCP_REGION" \
            --format="value(pemCaCertificates)" > "$pki_dir/$ca_type-ca/ca.crt.pem"
    else
        log_info "Using newly created $ca_type CA from $ca_type-ca-pool"
        gcloud privateca roots list --pool="$created_ca_pool" --location="$GCP_REGION" --format="value(pemCaCertificates)" --limit=1 > "$pki_dir/$ca_type-ca/ca.crt.pem"
    fi
}

initialize_pki_local() {
    log_info "Generating Local CAs..."
    generate_local_ca "factory-ca" "Nexus Factory CA (Local)" "$PKI_DIR"
    generate_local_ca "server-ca" "Nexus Server CA (Local)" "$PKI_DIR"
    generate_local_ca "registration-ca" "Nexus Registration CA (Local)" "$PKI_DIR"

    log_info "Generating Local Server Certificates..."
    generate_local_server_cert "keycloak" "IP.1 = 127.0.0.1\nDNS.1 = localhost\nDNS.2 = keycloak" "$PKI_DIR"
    generate_local_server_cert "registration" "IP.1 = 127.0.0.1\nDNS.1 = localhost\nDNS.2 = registration" "$PKI_DIR"
}

initialize_pki_remote() {
    log_info "Downloading Remote CAs..."
    download_remote_ca "server" "$EXISTING_SERVER_CA" "$EXISTING_SERVER_CA_POOL" "$CREATED_SERVER_CA_POOL" "$PKI_DIR"
    download_remote_ca "factory" "$EXISTING_FACTORY_CA" "$EXISTING_FACTORY_CA_POOL" "$CREATED_FACTORY_CA_POOL" "$PKI_DIR"

    log_info "Checking for local Registration CA..."
    if [ ! -f "$PKI_DIR/registration-ca/ca.key.pem" ] || [ ! -f "$PKI_DIR/registration-ca/ca.crt.pem" ]; then
        log_info "Generating new local Registration CA..."
        openssl genrsa -out "$PKI_DIR/registration-ca/ca.key.pem" 4096
        openssl req -new -x509 -days 3650 -key "$PKI_DIR/registration-ca/ca.key.pem" \
          -out "$PKI_DIR/registration-ca/ca.crt.pem" \
          -subj "/C=US/ST=State/L=City/O=SDV/OU=Registration/CN=Registration CA"
        log_info "${CHECK} Local Registration CA generated"
    else
        log_info "${CHECK} Local Registration CA already exists"
    fi

    log_info "Pre-generating Client Cert via Google CAS (Remote)..."
    openssl genpkey -algorithm RSA -out "$PYTHON_CERTS_DIR/client.key.pem"
    openssl req -new -key "$PYTHON_CERTS_DIR/client.key.pem" \
        -out "$PYTHON_CERTS_DIR/client.csr.pem" \
        -subj "/CN=VIN:12345678901234567 DEVICE:car/O=Valtech Mobility GmbH"
    gcloud privateca certificates create "car-$(date +%s)" \
        --issuer-pool="${EXISTING_FACTORY_CA_POOL:-$CREATED_FACTORY_CA_POOL}" --issuer-location="$GCP_REGION" \
        --csr="$PYTHON_CERTS_DIR/client.csr.pem" \
        --cert-output-file="$PYTHON_CERTS_DIR/client.crt.pem" \
        --validity="P30D" --quiet
    log_info "Client Certificate placed in $PYTHON_CERTS_DIR"

    touch "$PKI_DIR/server-ca/keycloak/keycloak.crt.pem"
    touch "$PKI_DIR/server-ca/keycloak/keycloak.key.pem"

    if [ -z "$EXISTING_SERVER_CA" ]; then
        log_info "Saving created CA pools to $ENV_FILE for future runs..."
        sed_inplace "s|^EXISTING_SERVER_CA=.*|EXISTING_SERVER_CA=\"server-root-ca\"|" "$ENV_FILE"
        sed_inplace "s|^EXISTING_SERVER_CA_POOL=.*|EXISTING_SERVER_CA_POOL=\"${CREATED_SERVER_CA_POOL}\"|" "$ENV_FILE"
        sed_inplace "s|^EXISTING_FACTORY_CA=.*|EXISTING_FACTORY_CA=\"factory-root-ca\"|" "$ENV_FILE"
        sed_inplace "s|^EXISTING_FACTORY_CA_POOL=.*|EXISTING_FACTORY_CA_POOL=\"${CREATED_FACTORY_CA_POOL}\"|" "$ENV_FILE"
        sed_inplace "s|^EXISTING_REG_CA=.*|EXISTING_REG_CA=\"registration-root-ca\"|" "$ENV_FILE"
        sed_inplace "s|^EXISTING_REG_CA_POOL=.*|EXISTING_REG_CA_POOL=\"${CREATED_REG_CA_POOL}\"|" "$ENV_FILE"
        log_info "${CHECK} CA configuration saved for reuse"
    fi
}


initialize_pki() {
    log_info "Initializing PKI ($PKI_STRATEGY)..."
    PKI_DIR="./cloud/registration/pki"
    PYTHON_CERTS_DIR="./cloud/registration/python/certificates"

    rm -rf "$PKI_DIR/server-ca" "$PKI_DIR/factory-ca" "$PKI_DIR/registration-ca"
    mkdir -p "$PKI_DIR/server-ca/keycloak" "$PKI_DIR/server-ca/registration" \
             "$PKI_DIR/factory-ca" "$PKI_DIR/registration-ca" \
             "$PYTHON_CERTS_DIR"

    if [ "$PKI_STRATEGY" == "local" ]; then
        # --- Step 11a: Initialize PKI in local mode
        initialize_pki_local
    else
        # --- Step 11b: Initialize PKI in remote mode
        initialize_pki_remote
    fi
}

upload_pki_secrets() {
    # Only upload Keycloak TLS secrets in local mode (they're empty in remote mode)
    if [ "$PKI_STRATEGY" == "local" ]; then
        log_info "Uploading Initial TLS Secrets..."
        add_secret "KEYCLOAK_TLS_CRT" "$(cat $PKI_DIR/server-ca/keycloak/keycloak.crt.pem)"
        add_secret "KEYCLOAK_TLS_KEY" "$(cat $PKI_DIR/server-ca/keycloak/keycloak.key.pem)"
    else
        log_info "Skipping Keycloak TLS secret upload (will be generated by pipeline in remote mode)..."
    fi

    # Upload Registration CA Certificates
    log_info "Uploading Registration CA certificates to Secret Manager..."

    if [ "$PKI_STRATEGY" == "local" ]; then
        # LOCAL mode: Upload all CA certs and keys (server certs generated by workflow after deployment)
        add_secret "SERVER_CA_CERT" "$(cat $PKI_DIR/server-ca/ca.crt.pem)"
        add_secret "SERVER_CA_KEY" "$(cat $PKI_DIR/server-ca/ca.key.pem)"
        add_secret "REGISTRATION_CA_CERT" "$(cat $PKI_DIR/registration-ca/ca.crt.pem)"
        add_secret "REGISTRATION_CA_KEY" "$(cat $PKI_DIR/registration-ca/ca.key.pem)"
        add_secret "REGISTRATION_FACTORY_CA_CERT" "$(cat $PKI_DIR/factory-ca/ca.crt.pem)"
        add_secret "REGISTRATION_FACTORY_CA_KEY"  "$(cat $PKI_DIR/factory-ca/ca.key.pem)"
        log_info "${CHECK} All CA certificates and keys uploaded to Secret Manager (LOCAL mode)"
        log_info "  Note: Server certificates (registration, keycloak) will be generated by GitHub Actions workflows after deployment"
    else
        # REMOTE mode: Skip server certs (generated by pipeline), upload CA certs and Registration CA key
        add_secret "REGISTRATION_CA_CERT" "$(cat $PKI_DIR/registration-ca/ca.crt.pem)"
        add_secret "REGISTRATION_CA_KEY" "$(cat $PKI_DIR/registration-ca/ca.key.pem)"
        add_secret "REGISTRATION_FACTORY_CA_CERT" "$(cat $PKI_DIR/factory-ca/ca.crt.pem)"
        log_info "${CHECK} CA certificates uploaded (REMOTE mode)"
        log_info "${CHECK} Registration CA key uploaded (for signing vehicle operational certs)"
        log_info "  Note: Server certificates will be generated by GitHub Actions pipeline"
    fi
}

# Deleting the hostname secrets is only half of it: config.sh writes their
# values back into .bootstrap_env during a bootstrap, and the teardown uploads
# that file to the bucket. A reused file therefore feeds the stale value straight
# back into a freshly created secret, and a remote platform composes
# "<stale-ip>.<base-domain>" exactly as before.
#
# Only values that look like an IPv4 address are reset — that is what the local
# path writes. A deliberately chosen hostname is left alone.
reset_env_file_hostnames() {
    local ipv4='^"?[0-9]{1,3}(\.[0-9]{1,3}){3}"?$'
    local key default current
    for pair in "KEYCLOAK_HOSTNAME=keycloak" "NATS_HOSTNAME=nats" \
                "REGISTRATION_HOSTNAME=registration" "FLEETVIEW_HOSTNAME=fleetview"; do
        key="${pair%%=*}"; default="${pair#*=}"
        current=$(grep "^${key}=" "$ENV_FILE" 2>/dev/null | cut -d= -f2-)
        if [[ "$current" =~ $ipv4 ]]; then
            log_info "  Resetting ${key} (was ${current}) to ${default}"
            sed_inplace "s|^${key}=.*|${key}=\"${default}\"|" "$ENV_FILE"
        fi
    done
    # The next bootstrap generates its own; leaving the old one behind makes a
    # fresh environment inherit a suffix that names resources that are gone.
    sed_inplace "s|^DEPLOYMENT_SUFFIX=.*|DEPLOYMENT_SUFFIX=\"\"|" "$ENV_FILE"
}

delete_gcp_secrets() {

    # List of all secrets created by bootstrap-platform-ca.sh
    SECRETS_TO_DELETE=(
        # Per-environment service hostnames. With local PKI these hold the
        # LoadBalancer IP (build-push-deploy-registration.yaml:587), and
        # config.sh reads them back into .bootstrap_env. Left behind, the next
        # environment inherits them: a remote platform then builds
        # "<stale-ip>.<base-domain>" and its clients cannot resolve it.
        "REGISTRATION_HOSTNAME"
        "NATS_HOSTNAME"
        "KEYCLOAK_HOSTNAME"

        # FleetView's hostname is never overwritten with an IP, but it is
        # inherited the same way: add_secret skips a secret that already has a
        # version, so the next environment keeps this one's name whatever its
        # .bootstrap_env says. Added with 1.2.1 and missed here until now.
        "FLEETVIEW_HOSTNAME"

        # Infrastructure secrets (always created)
        "GCP_REGION"
        "DEPLOY_MODE"
        "GCP_PROJECT_ID"
        "EXTERNAL_SECRETS_OPERATOR_GCP_SERVICE_ACCOUNT"
        "KEYCLOAK_GCP_SERVICE_ACCOUNT"
        "BIGTABLE_CONNECTOR_GCP_SERVICE_ACCOUNT"
        "FLEET_UI_GCP_SERVICE_ACCOUNT"
        "VIN_REGISTRY_GCP_SERVICE_ACCOUNT"
        "KEYCLOAK_DB_PASSWORD"
        "KEYCLOAK_ADMIN_PASSWORD"
        "NATS_SERVER_USER"
        "NATS_SERVER_PASSWORD"
        "NATS_AUTH_CALLOUT_PASSWORD"  # Service user for nats-auth-callout pod
        "NATS_CONNECTOR_PASSWORD"  # Restricted connector user for BigTable connector (read-only telemetry access)
        "NATS_GRANT_READER_PASSWORD"  # Increment 2.2: the auth-callout's read-only access to the grant store
        "NATS_REGISTRY_PASSWORD"  # Increment 2.2: the Cloud Service Registry
        "KEYCLOAK_INSTANCE_CON_SQL_PROXY"
        "IMAGE_REPO"
        "JWT_ACC_SIGNING_KEY"
        "NATS_AUTH_CALLOUT_NKEY_PUB"
        "${ENV}-keycloak-hostname"
        "${ENV}-nats-hostname"
        "${ENV}-registration-hostname"

        # PKI secrets (always created)
        "REGISTRATION_CA_CERT"
        "REGISTRATION_CA_KEY"
        "REGISTRATION_FACTORY_CA_CERT"
        "REGISTRATION_FACTORY_CA_KEY"

        # Remote mode secrets (may not exist in local mode)
        "BASE_DOMAIN"
        "SERVER_CA_POOL"
        "FACTORY_CA_POOL"
        "SERVER_CA"
        "FACTORY_CA"
        "KEYCLOAK_HOSTNAME"
        "NATS_HOSTNAME"
        "REGISTRATION_HOSTNAME"

        # Cloud Build mode dependent secrets (may not exist in GitHub Actions mode)
        "GKE_CLUSTER_NAME"
        "ENV"
        "PKI_STRATEGY"

        # Local mode secrets (may not exist in remote mode)
        "KEYCLOAK_TLS_CRT"
        "KEYCLOAK_TLS_KEY"
        "SERVER_CA_CERT"
        "SERVER_CA_KEY"

        # Server certificates (created by workflows)
        "REGISTRATION_SERVER_TLS_CERT"
        "REGISTRATION_SERVER_TLS_KEY"

        # KEYCLOAK_JWK_URI is no longer created — nothing ever read it. It stays in
        # this list so tearing down an older installation still removes it.
        "KEYCLOAK_JWK_URI"
        "KEYCLOAK_JWK_B64"

        # Webclient secrets (WEBCLIENT_DB_PASSWORD and POSTGRES_DB_PASSWORD are
        # managed by Terraform — terraform destroy removes them automatically)
        "NEXTAUTH_SECRET"
        "NEXT_PUBLIC_GOOGLE_MAPS_API_KEY"
        "NEXT_PUBLIC_GOOGLE_MAPS_MAP_ID"

        # Keycloak web client secrets (created by deploy-keycloak.yaml)
        "KEYCLOAK_CLIENT_ID_WEB_CLIENT"
        "KEYCLOAK_CLIENT_SECRET_WEB_CLIENT"
        "KEYCLOAK_ISSUER"

        # Certificate validity, taken from .bootstrap_env during the bootstrap.
        # Same inheritance as the hostnames above: left behind, a later
        # environment's setting has no effect and nothing says so.
        "OPERATIONAL_CERT_VALIDITY"
        "FACTORY_HELPER_CERT_VALIDITY_DAYS"

        # Written by the deploy pipelines rather than by add_secret, so a later
        # install does overwrite them. Removed anyway: a torn-down project
        # should hold neither a service's private key nor Keycloak credentials.
        #
        # The FleetView and Factory Helper pairs exist only with remote PKI, which
        # is why they were missed the first time round: the environment that was
        # checked then had been installed with local PKI, so they were not there
        # to be seen. All 57 secret names written anywhere under iac/ are now on
        # this list.
        "NATS_LEAF_TLS_CERT"
        "NATS_LEAF_TLS_KEY"
        "FLEETVIEW_TLS_CRT"
        "FLEETVIEW_TLS_KEY"
        "FACTORY_HELPER_TLS_CERT"
        "FACTORY_HELPER_TLS_KEY"
        "FACTORY_OPERATOR_CLIENT_SECRET"
        "NEXUS_FLEET_INITIAL_PASSWORD"

        # Terraform-managed secrets
        "BIGTABLE_INSTANCE_ID"
        "CLOUD_SQL_INSTANCE_CONNECTION_NAME"
        "NEXTAUTH_URL"
    )

    log_info "Deleting ${#SECRETS_TO_DELETE[@]} secrets..."

    local failed=0 describe_output
    for secret in "${SECRETS_TO_DELETE[@]}"; do
        if describe_output=$(gcloud secrets describe "$secret" --project="$GCP_PROJECT_ID" 2>&1); then
            log_info "  - Deleting secret: $secret"
            if ! gcloud secrets delete "$secret" --project="$GCP_PROJECT_ID" --quiet; then
                log_warn "    Failed to delete $secret"
                failed=$((failed + 1))
            fi
        elif grep -qiE 'NOT_FOUND|was not found' <<<"$describe_output"; then
            log_info "  - Secret '$secret' not found (already deleted or never created)"
        else
            # Anything other than NOT_FOUND must not read as success. This used to
            # swallow SERVICE_DISABLED — Terraform disabled the Secret Manager API
            # on destroy, every secret survived, and the next bootstrap in the same
            # project inherited ENV and GKE_CLUSTER_NAME from its predecessor.
            log_warn "    Cannot check $secret: $(head -1 <<<"$describe_output")"
            failed=$((failed + 1))
        fi
    done

    if [ "$failed" -gt 0 ]; then
        log_warn "Secret Manager cleanup INCOMPLETE — $failed secret(s) may still exist."
        log_warn "A later bootstrap in this project would inherit them; delete them by hand."
    else
        log_info "Secret Manager cleanup complete."
    fi
    echo ""
}
