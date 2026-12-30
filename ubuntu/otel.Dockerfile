# syntax=docker/dockerfile:1
# =============================================================================
# otel.Dockerfile — OpenSearch observability-stack, ALL-IN-ONE (demos removed)
#
# Source: https://github.com/opensearch-project/observability-stack
#   pinned commit: 489b5ae0934348052734e63f71665905ac93bc6f (main, 2026-12-17)
#   docker-compose.yml  +  docker-compose.local-opensearch.yml
#                       +  docker-compose.local-opensearch-dashboards.yml
#   Base image: ubuntu:26.04. All components are copied out of their official
#   pinned images, so the runtime layer matches upstream exactly.
#
# Removed (demo/example workloads):
#   - otel-demo overlay  (astronomy shop: frontend, ad, cart, checkout,
#     currency, email, image-provider, load-generator, payment,
#     product-catalog, product-reviews, quote, recommendation, shipping,
#     frontend-proxy/envoy, flagd, kafka, llm, valkey, postgres, grafana,
#     jaeger, tracetest)
#   - examples overlay    (weather-agent, canary)
#   - agent-eval-llm + ebpf demos
#   - demo dashboards     (astronomy shop, service telemetry, ebpf example,
#     demo viz dashboards)
#   - collector config:   prometheus/envoy receiver (demo frontend-proxy scrape)
#   - alertmanager:       otel-demo routes/receivers, dummy receivers,
#                         demo inhibit rules
#
# Components in this single container (supervised by /usr/local/bin/start-stack.sh):
#   OpenSearch             3.10.0                    9200 (http) 9600
#   OpenSearch Dashboards  3.10.0                    5601
#   OTel Collector contrib 0.156.0                   4317 (otlp/gRPC)
#                                                    4318 (otlp/HTTP)
#                                                    8888 (self metrics)
#   Data Prepper           2.18.0-SNAPSHOT-rc1       21890 (otlp)  21892
#   Cortex ("prometheus")  v1.18.1                   9090
#   Alertmanager           v0.27.0                   9093
#   elasticsearch-exporter v1.10.0                   9114
#
# Build (context can be empty — configs are fetched from the repo at build time):
#   docker build -f otel.Dockerfile -t observability-stack:local .
#
# Run:
#   docker run -d --name observability-stack \
#     --ulimit memlock=-1:-1 --ulimit nofile=65536:65536 \
#     -p 9200:9200 -p 9600:9600 -p 5601:5601 \
#     -p 4317:4317 -p 4318:4318 -p 8888:8888 \
#     -p 21890:21890 -p 21892:21892 \
#     -p 9090:9090 -p 9093:9093 -p 9114:9114 \
#     -v os-data:/usr/share/opensearch/data \
#     -v cortex-data:/data \
#     -v am-data:/var/lib/alertmanager \
#     -v os-logs:/var/log/otel-stack \
#     observability-stack:local
#
#   First boot takes a few minutes (ISM/index-template init, dashboard import).
#   Supervisor log: `docker logs observability-stack`; service logs:
#   /var/log/otel-stack/*.log. Container exits non-zero if any core service
#   dies, so a restart policy (unless-stopped / always) revives the stack.
#
#   Cloud Director: run this container in the VM, then power off and
#   Capture VApp → vApp template (golden image).
#
# TLS: no service terminates SSL — every endpoint speaks plain HTTP
#   (OpenSearch security-http ssl off, DP sinks/collector/exporter http,
#   OSD http). Terminate TLS at the reverse proxy in front of the VM.
#
# SSH: root@<container>:22 — root login, password (root/root) AND pubkey auth.
#   Files from ./sshd_config and ./authorized_keys (baked in at build AND
#   mounted read-only by docker-compose.local.yml → edit without rebuild).
#
# All settings below are env-overridable (docker run -e ...).
# =============================================================================

ARG OPENSEARCH_VERSION=3.10.0
ARG OPENSEARCH_DASHBOARDS_VERSION=3.10.0
ARG OTEL_COLLECTOR_VERSION=0.156.0
ARG DATA_PREPPER_IMAGE=sgguruda62324/opensearch-data-prepper:2.18.0-SNAPSHOT-rc1
ARG CORTEX_VERSION=v1.18.1
ARG ALERTMANAGER_VERSION=v0.27.0
ARG ES_EXPORTER_VERSION=v1.10.0
ARG STACK_REPO=opensearch-project/observability-stack
# pinned to main @ 2026-12-17 (489b5ae0) — bump deliberately, not via moving head
ARG STACK_REF=489b5ae0934348052734e63f71665905ac93bc6f

# ---------------------------------------------------------------------------
# Component sources (pinned upstream images)
# ---------------------------------------------------------------------------
FROM opensearchproject/opensearch:${OPENSEARCH_VERSION}                       AS src-opensearch
FROM opensearchproject/opensearch-dashboards:${OPENSEARCH_DASHBOARDS_VERSION} AS src-osd
FROM ${DATA_PREPPER_IMAGE}                                                     AS src-dataprepper
FROM otel/opentelemetry-collector-contrib:${OTEL_COLLECTOR_VERSION}           AS src-collector
FROM cortexproject/cortex:${CORTEX_VERSION}                                   AS src-cortex
FROM prom/alertmanager:${ALERTMANAGER_VERSION}                                AS src-alertmanager
FROM prometheuscommunity/elasticsearch-exporter:${ES_EXPORTER_VERSION}        AS src-exporter

# ---------------------------------------------------------------------------
# Stack configs from the upstream repo (demo files dropped here)
# ---------------------------------------------------------------------------
FROM ubuntu:26.04 AS stack-src
ARG STACK_REPO
ARG STACK_REF
# NOTE: ADD wouldn't extract here — the codeload URL ends in /<ref>, not
# .tar.gz, so BuildKit stores it as a plain file. curl|tar is deterministic.
RUN apt-get update \
    && apt-get install -y --no-install-recommends curl ca-certificates \
    && rm -rf /var/lib/apt/lists/*
RUN set -eux; \
    mkdir -p /tmp/stack; \
    curl -fsSL "https://codeload.github.com/${STACK_REPO}/tar.gz/${STACK_REF}" | tar -xz -C /tmp/stack; \
    src="$(find /tmp/stack -mindepth 1 -maxdepth 1 -type d | head -1)"; \
    test -n "$src"; \
    mkdir -p /out; \
    cp -r "$src/docker-compose" /out/docker-compose; \
    cp "$src/.env" /out/.env; \
    # demo dashboards removed
    rm -rf /out/docker-compose/opensearch-dashboards/init/demo-dashboards \
           /out/docker-compose/opensearch-dashboards/init/dashboard-astronomy-shop.ndjson \
           /out/docker-compose/opensearch-dashboards/init/dashboard-astronomy-service-telemetry.ndjson \
           /out/docker-compose/opensearch-dashboards/init/dashboard-ebpf-example.ndjson; \
    # init-stack-monitors.py hardcodes the compose service name
    sed -i 's|https://opensearch:9200|http://localhost:9200|' \
        /out/docker-compose/opensearch-dashboards/init/init-stack-monitors.py

# ---------------------------------------------------------------------------
# Final image
# ---------------------------------------------------------------------------
FROM ubuntu:26.04

ARG OPENSEARCH_VERSION
ARG OPENSEARCH_DASHBOARDS_VERSION
ARG OTEL_COLLECTOR_VERSION
ARG DATA_PREPPER_IMAGE
ARG CORTEX_VERSION
ARG ALERTMANAGER_VERSION
ARG ES_EXPORTER_VERSION
ARG STACK_REPO
ARG STACK_REF

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        openssh-server \
        python3 \
        python3-requests \
        python3-yaml \
    && rm -rf /var/lib/apt/lists/*

# --- component runtimes (official install paths preserved) ------------------
COPY --from=src-opensearch   /usr/share/opensearch            /usr/share/opensearch
COPY --from=src-osd          /usr/share/opensearch-dashboards /usr/share/opensearch-dashboards
COPY --from=src-dataprepper  /usr/share/data-prepper          /usr/share/data-prepper
# JDK for Data Prepper (its image ships temurin-17 under /usr/lib/jvm)
COPY --from=src-dataprepper  /usr/lib/jvm                     /opt/java
COPY --from=src-collector    /otelcol-contrib                      /usr/local/bin/otelcol-contrib
COPY --from=src-cortex       /bin/cortex                           /usr/local/bin/cortex
COPY --from=src-alertmanager /bin/alertmanager                     /usr/local/bin/alertmanager
COPY --from=src-exporter     /bin/elasticsearch_exporter           /usr/local/bin/elasticsearch-exporter

# --- stack configs -----------------------------------------------------------
COPY --from=stack-src /out/.env                                      /usr/share/doc/observability-stack.env
COPY --from=stack-src /out/docker-compose/otel-collector/config.yaml /etc/otel-stack/collector/config.yaml
COPY --from=stack-src /out/docker-compose/data-prepper/             /etc/otel-stack/data-prepper/
COPY --from=stack-src /out/docker-compose/cortex/cortex.yaml        /etc/otel-stack/cortex/cortex.yaml
COPY --from=stack-src /out/docker-compose/cortex/init-cortex-rules.py /config/init/init-cortex-rules.py
COPY --from=stack-src /out/docker-compose/prometheus/rules-stack/   /rules/stack/
COPY --from=stack-src /out/docker-compose/alertmanager/alertmanager.template.yml /etc/otel-stack/alertmanager/alertmanager.template.yml
COPY --from=stack-src /out/docker-compose/opensearch-dashboards/opensearch_dashboards.template.yml /etc/otel-stack/osd/opensearch_dashboards.template.yml
# flat /config layout expected by init-opensearch-dashboards.py
COPY --from=stack-src /out/docker-compose/opensearch-dashboards/init/init-opensearch-dashboards.py /config/init/init-opensearch-dashboards.py
COPY --from=stack-src /out/docker-compose/opensearch-dashboards/init/init-stack-monitors.py        /config/init/init-stack-monitors.py
COPY --from=stack-src /out/docker-compose/opensearch-dashboards/init/architecture.png             /config/architecture.png
COPY --from=stack-src /out/docker-compose/opensearch-dashboards/dashboard-opensearch-health.yaml  /config/
COPY --from=stack-src /out/docker-compose/opensearch-dashboards/dashboard-pipeline-health.yaml    /config/
COPY --from=stack-src /out/docker-compose/opensearch-dashboards/saved-queries-traces.yaml         /config/
COPY --from=stack-src /out/docker-compose/opensearch-dashboards/saved-queries-metrics.yaml        /config/
COPY --from=stack-src /out/docker-compose/data-prepper/otel-v1-genai-evaluation-index-template.json /config/genai-evaluation/
COPY --from=stack-src /out/docker-compose/data-prepper/otel-v1-genai-evaluation-policy.json        /config/genai-evaluation/

# --- ssh: root login, password + pubkey auth (files from build context) -----
COPY authorized_keys /root/.ssh/authorized_keys
COPY sshd_config     /etc/ssh/sshd_config
RUN set -eux; \
    mkdir -p /root/.ssh /run/sshd; \
    chmod 700 /root/.ssh; \
    chmod 600 /root/.ssh/authorized_keys; \
    chmod 644 /etc/ssh/sshd_config; \
    ssh-keygen -A; \
    echo 'root:root' | chpasswd

# --- build-time demo trim of the configs ------------------------------------
# collector:  drop prometheus/envoy receiver (+ its demo comments) and the
#             pipeline reference; alertmanager: drop otel-demo routes,
#             otel-demo + dummy receivers and the demo inhibit rules.
RUN python3 - <<'PY'
import re

def read(p):
    with open(p) as f: return f.read().splitlines()

def write(p, ls):
    with open(p, "w") as f: f.write("\n".join(ls) + "\n")

def ind(l): return len(l) - len(l.lstrip())

def drop_entry(lines, pat, base):
    """Drop the mapping/list entry matching `pat` (at indent `base`),
    including its preceding comment lines and its indented body."""
    i = next(k for k, l in enumerate(lines) if re.match(pat, l))
    s = i
    while s - 1 >= 0 and lines[s - 1].lstrip().startswith("#") and ind(lines[s - 1]) == base:
        s -= 1
    e = i + 1
    while e < len(lines) and (lines[e].strip() == "" or ind(lines[e]) > base):
        e += 1
    return lines[:s] + lines[e:]

# --- otel collector config ---
p = "/etc/otel-stack/collector/config.yaml"
ls = read(p)
ls = drop_entry(ls, r"^  prometheus/envoy:\s*$", 2)
ls = [re.sub(r",\s*prometheus/envoy\]", "]", l) for l in ls]
write(p, ls)

# --- alertmanager template ---
p = "/etc/otel-stack/alertmanager/alertmanager.template.yml"
ls = read(p)
# routes section holds only demo sub-routes -> drop the whole section
i = next(k for k, l in enumerate(ls) if l.rstrip() == "  routes:")
e = i + 1
while e < len(ls) and (ls[e].strip() == "" or ind(ls[e]) > 2):
    e += 1
ls = ls[:i] + ls[e:]
for pat in (r"^  - name: 'dummy-pagerduty'\s*$",
            r"^  - name: 'dummy-email'\s*$",
            r"^  - name: 'dummy-slack'\s*$",
            r"^  - name: 'otel-demo-warning'\s*$",
            r"^  - name: 'otel-demo-critical'\s*$"):
    ls = drop_entry(ls, pat, 2)
# inhibit_rules section is demo-only -> drop to EOF (absorb its leading comment)
i = next(k for k, l in enumerate(ls) if l.rstrip() == "inhibit_rules:")
while i - 1 >= 0 and (ls[i - 1].strip() == "" or ls[i - 1].lstrip().startswith("#")):
    i -= 1
ls = ls[:i]
write(p, ls)

print("trimmed: collector config + alertmanager template")
PY

# --- Data Prepper env (mirrors its official image) --------------------------
ENV DATA_PREPPER_PATH=/usr/share/data-prepper \
    ENV_CONFIG_FILEPATH=/usr/share/data-prepper/config/data-prepper-config.yaml \
    ENV_PIPELINE_FILEPATH=/usr/share/data-prepper/pipelines/pipelines.yaml

# --- runtime settings (all overridable at `docker run -e`) ------------------
ENV OPENSEARCH_PROTOCOL=http \
    OPENSEARCH_HOST=127.0.0.1 \
    OPENSEARCH_PORT=9200 \
    OPENSEARCH_USER=admin \
    OPENSEARCH_PASSWORD=admin \
    OPENSEARCH_JAVA_OPTS="-Xms1g -Xmx1g -XX:-UseBASE64Intrinsics" \
    OPENSEARCH_DATASOURCE_MASTER_KEY=BTqK4Ytdz67La1kShIKV3Pu9 \
    OPENSEARCH_DASHBOARDS_PROTOCOL=http \
    OPENSEARCH_DASHBOARDS_HOST=127.0.0.1 \
    OPENSEARCH_DASHBOARDS_PORT=5601 \
    PROMETHEUS_HOST=127.0.0.1 \
    PROMETHEUS_PORT=9090 \
    PROMETHEUS_RETENTION=15d \
    ALERTMANAGER_HOST=127.0.0.1 \
    ALERTMANAGER_PORT=9093 \
    ISM_RETENTION_DAYS=7 \
    GOMEMLIMIT=160MiB

RUN mkdir -p /var/log/otel-stack /var/lib/alertmanager \
             /usr/share/opensearch/data /data

# ---------------------------------------------------------------------------
# Supervisor / entrypoint
# ---------------------------------------------------------------------------
COPY <<'EOF' /usr/local/bin/start-stack.sh
#!/usr/bin/env bash
# All-in-one entrypoint for the observability-stack image (demos removed).
# Mirrors docker-compose.yml + local-opensearch + local-osd includes:
#   render configs -> OpenSearch -> evaluation-index init -> Alertmanager ->
#   Cortex -> cortex rules + monitors -> Dashboards -> dashboards init ->
#   Data Prepper / OTel Collector / ES exporter -> field-refresh backstop.
set -u

LOG_DIR=/var/log/otel-stack
mkdir -p "$LOG_DIR"

OS_PROTO="${OPENSEARCH_PROTOCOL:-http}"
OS_HOST="${OPENSEARCH_HOST:-127.0.0.1}"
OS_PORT="${OPENSEARCH_PORT:-9200}"
OS_USER="${OPENSEARCH_USER:-admin}"
OS_PASS="${OPENSEARCH_PASSWORD:-admin}"
OS_URL="${OS_PROTO}://${OS_HOST}:${OS_PORT}"
OSD_PROTO="${OPENSEARCH_DASHBOARDS_PROTOCOL:-http}"
OSD_HOST="${OPENSEARCH_DASHBOARDS_HOST:-127.0.0.1}"
OSD_PORT="${OPENSEARCH_DASHBOARDS_PORT:-5601}"
PROM_HOST="${PROMETHEUS_HOST:-127.0.0.1}"
PROM_PORT="${PROMETHEUS_PORT:-9090}"
AM_HOST="${ALERTMANAGER_HOST:-127.0.0.1}"
AM_PORT="${ALERTMANAGER_PORT:-9093}"

# env consumed by the python init scripts
export OPENSEARCH_PROTOCOL="$OS_PROTO" OPENSEARCH_HOST="$OS_HOST" OPENSEARCH_PORT="$OS_PORT"
export OPENSEARCH_USER="$OS_USER" OPENSEARCH_PASSWORD="***"
export OPENSEARCH_DASHBOARDS_PROTOCOL="$OSD_PROTO" OPENSEARCH_DASHBOARDS_HOST="$OSD_HOST" OPENSEARCH_DASHBOARDS_PORT="$OSD_PORT"
export PROMETHEUS_HOST="$PROM_HOST" PROMETHEUS_PORT="$PROM_PORT"
export ALERTMANAGER_HOST="$AM_HOST" ALERTMANAGER_PORT="$AM_PORT"
export ISM_RETENTION_DAYS="${ISM_RETENTION_DAYS:-7}"
export CORTEX_URL="http://${PROM_HOST}:${PROM_PORT}"

FATAL_PIDS=()
log() { echo "[$(date '+%H:%M:%S')] $*"; }

spawn() { # spawn <name> <cmd...>  (stdout/stderr -> $LOG_DIR/<name>.log)
    local name="$1"; shift
    log "start: $name"
    "$@" >>"$LOG_DIR/$name.log" 2>&1 &
    FATAL_PIDS+=("$name:$!")
}

wait_url() { # wait_url <name> <url> [user:pass] [timeout_s]
    local name="$1" url="$2" auth="${3:-}" t="${4:-300}" i=0
    while true; do
        if [ -n "$auth" ]; then
            curl -sfk -o /dev/null -u "$auth" "$url" && { log "$name ready"; return 0; }
        else
            curl -sf -o /dev/null "$url" && { log "$name ready"; return 0; }
        fi
        sleep 2; i=$((i + 2))
        if [ "$i" -ge "$t" ]; then
            log "$name NOT ready after ${t}s (see $LOG_DIR/$name.log)"
            return 1
        fi
    done
}

# ------------------------------------------------------------------ configs
log "rendering configs"

sed -e "s|OPENSEARCH_USER|$OS_USER|g" \
    -e "s|OPENSEARCH_PASSWORD|$OS_PASS|g" \
    -e "s|OPENSEARCH_PROTOCOL|$OS_PROTO|g" \
    -e "s|OPENSEARCH_HOST|$OS_HOST|g" \
    -e "s|OPENSEARCH_PORT|$OS_PORT|g" \
    -e "s|PROMETHEUS_HOST|$PROM_HOST|g" \
    -e "s|PROMETHEUS_PORT|$PROM_PORT|g" \
    /etc/otel-stack/data-prepper/pipelines.template.yaml \
    > /usr/share/data-prepper/pipelines/pipelines.yaml
cp /etc/otel-stack/data-prepper/data-prepper-config.yaml \
   /usr/share/data-prepper/config/data-prepper-config.yaml

sed -e "s|data-prepper:21890|${OS_HOST}:21890|g" \
    -e "s|prometheus:9090|${PROM_HOST}:${PROM_PORT}|g" \
    /etc/otel-stack/collector/config.yaml \
    > /etc/otel-stack/collector/config.yaml.rendered

sed -e "s|alertmanager:9093|${AM_HOST}:${AM_PORT}|g" \
    /etc/otel-stack/cortex/cortex.yaml \
    > /etc/otel-stack/cortex/cortex.yaml.rendered

sed -e "s|OPENSEARCH_USER|$OS_USER|g" \
    -e "s|OPENSEARCH_PASSWORD|$OS_PASS|g" \
    -e "s|https://opensearch:9200|${OS_PROTO}://${OS_HOST}:${OS_PORT}|g" \
    /etc/otel-stack/alertmanager/alertmanager.template.yml \
    > /etc/otel-stack/alertmanager/alertmanager.yml

sed -e "s|OPENSEARCH_HOSTS|${OS_PROTO}://${OS_HOST}:${OS_PORT}|g" \
    -e "s|OPENSEARCH_USER|$OS_USER|g" \
    -e "s|OPENSEARCH_PASSWORD|$OS_PASS|g" \
    /etc/otel-stack/osd/opensearch_dashboards.template.yml \
    > /usr/share/opensearch-dashboards/config/opensearch_dashboards.yml

# ----------------------------------------------------------------------- sshd
mkdir -p /run/sshd
spawn sshd /usr/sbin/sshd -D -e

# ---------------------------------------------------------------- OpenSearch
export cluster.name=observability-stack-cluster
export node.name=observability-stack-node
export discovery.type=single-node
export bootstrap.memory_lock="${BOOTSTRAP_MEMORY_LOCK:-true}"
export OPENSEARCH_JAVA_OPTS="${OPENSEARCH_JAVA_OPTS:--Xms1g -Xmx1g -XX:-UseBASE64Intrinsics}"
export OPENSEARCH_INITIAL_ADMIN_PASSWORD="***"
export plugins.query.datasources.encryption.masterkey="${OPENSEARCH_DATASOURCE_MASTER_KEY:-BTqK4Ytdz67La1kShIKV3Pu9}"
# plain HTTP everywhere — TLS is terminated at the reverse proxy
export plugins.security.ssl.http.enabled="${OPENSEARCH_SECURITY_HTTP_SSL_ENABLED:-false}"

spawn opensearch bash -c 'cd /usr/share/opensearch && exec bin/opensearch'
wait_url opensearch "${OS_URL}/_cluster/health" "$OS_USER:$OS_PASS" 600 \
    || log "continuing despite OpenSearch health timeout"

# --------------------------------------------- genai evaluation index init
# Must finish before Data Prepper starts (write alias requirement).
python3 -u /config/init/init-opensearch-dashboards.py evaluation-index \
    >>"$LOG_DIR/init-evaluation.log" 2>&1 \
    || log "evaluation-index init failed (non-fatal)"

# ------------------------------------------------------------- Alertmanager
spawn alertmanager /usr/local/bin/alertmanager \
    --config.file=/etc/otel-stack/alertmanager/alertmanager.yml \
    --storage.path=/var/lib/alertmanager \
    --web.listen-address=":${AM_PORT}"
wait_url alertmanager "http://${AM_HOST}:${AM_PORT}/-/healthy" "" 120 \
    || log "continuing despite Alertmanager health timeout"

# ------------------------------------------------------------------- Cortex
spawn cortex /usr/local/bin/cortex \
    -config.file=/etc/otel-stack/cortex/cortex.yaml.rendered \
    -compactor.blocks-retention-period="${PROMETHEUS_RETENTION:-15d}"
wait_url cortex "http://${PROM_HOST}:${PROM_PORT}/ready" "" 300 \
    || log "continuing despite Cortex health timeout"

# --------------------------------------------- cortex rules + stack monitors
python3 -u /config/init/init-cortex-rules.py >>"$LOG_DIR/init-rules.log" 2>&1 \
    || log "cortex rules init failed (non-fatal)"
python3 -u /config/init/init-stack-monitors.py >>"$LOG_DIR/init-monitors.log" 2>&1 \
    || log "stack monitors init failed (non-fatal)"

# -------------------------------------------------------- OpenSearch Dashboards
spawn dashboards bash -c \
    'cd /usr/share/opensearch-dashboards && OPENSEARCH_DASHBOARD_PORT='"$OSD_PORT"' exec ./opensearch-dashboards-docker-entrypoint.sh opensearch-dashboards'
wait_url dashboards "http://${OSD_HOST}:${OSD_PORT}/api/status" "" 300 \
    || log "continuing despite Dashboards health timeout"

# workspace / index patterns / saved queries / datasources
python3 -u /config/init/init-opensearch-dashboards.py >>"$LOG_DIR/init-dashboards.log" 2>&1 \
    || log "dashboards init failed (non-fatal)"

# ------------------------------------------- Data Prepper / Collector / Exporter
JAVA_HOME="$(find /opt/java -maxdepth 1 -mindepth 1 -type d | head -1)"
export JAVA_HOME
export PATH="$JAVA_HOME/bin:$PATH"

spawn data-prepper bash -c 'cd /usr/share/data-prepper && exec bin/data-prepper'
spawn otel-collector /usr/local/bin/otelcol-contrib \
    --config=/etc/otel-stack/collector/config.yaml.rendered
spawn opensearch-exporter /usr/local/bin/elasticsearch-exporter \
    --es.uri="$OS_URL" --es.ssl-skip-verify --es.all --es.indices --es.shards

# field-refresh backstop (non-fatal; self-heals index pattern field maps)
python3 -u /config/init/init-opensearch-dashboards.py refresh-loop \
    >>"$LOG_DIR/field-refresh.log" 2>&1 &

# ------------------------------------------------------------------ supervise
log "all services spawned; supervising (logs: $LOG_DIR)"
trap 'trap - TERM INT; log "shutting down"; kill 0' TERM INT

while true; do
    sleep 5
    for entry in "${FATAL_PIDS[@]}"; do
        pid="${entry##*:}"
        if ! kill -0 "$pid" 2>/dev/null; then
            log "FATAL: ${entry%%:*} (pid $pid) exited — stopping container"
            kill 0
            exit 1
        fi
    done
done
EOF
RUN chmod +x /usr/local/bin/start-stack.sh

EXPOSE 22 9200 9600 5601 4317 4318 8888 21890 21892 9090 9093 9114

VOLUME ["/usr/share/opensearch/data", "/data", "/var/lib/alertmanager", "/var/log/otel-stack"]

HEALTHCHECK --interval=30s --timeout=10s --start-period=600s --retries=3 \
    CMD curl -sfk -u "${OPENSEARCH_USER}:${OPENSEARCH_PASSWORD}" \
        "${OPENSEARCH_PROTOCOL}://${OPENSEARCH_HOST}:${OPENSEARCH_PORT}/_cluster/health" \
        | grep -qE '"status":"(green|yellow)"'

LABEL org.opencontainers.image.title="observability-stack-all-in-one" \
      org.opencontainers.image.description="OpenSearch observability-stack (no demos) in a single ubuntu:26.04 image" \
      org.opencontainers.image.source="https://github.com/opensearch-project/observability-stack" \
      org.opencontainers.image.version="${OPENSEARCH_VERSION}" \
      io.vpg.component.opensearch="${OPENSEARCH_VERSION}" \
      io.vpg.component.opensearch-dashboards="${OPENSEARCH_DASHBOARDS_VERSION}" \
      io.vpg.component.otel-collector-contrib="${OTEL_COLLECTOR_VERSION}" \
      io.vpg.component.data-prepper="${DATA_PREPPER_IMAGE}" \
      io.vpg.component.cortex="${CORTEX_VERSION}" \
      io.vpg.component.alertmanager="${ALERTMANAGER_VERSION}" \
      io.vpg.component.elasticsearch-exporter="${ES_EXPORTER_VERSION}"

ENTRYPOINT ["/usr/local/bin/start-stack.sh"]