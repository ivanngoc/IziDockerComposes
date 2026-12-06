# Examples
ready to use
https://github.com/opensearch-project/observability-stack/tree/main
repo paths:
```txt
docker-compose\otel-collector\config.yaml
```
```bash
apt update
apt install -y curl 
curl -fsSL https://get.docker.com -o get-docker.sh && sh get-docker.sh
curl -fsSL https://raw.githubusercontent.com/opensearch-project/observability-stack/main/install.sh | bash

curl -k -u admin:My_password_123!@# https://observability.home:9200/_cat/indices?v
```

# Proxmox

```bash
nano /etc/pve/lxc/130.conf
```

```txt
lxc.prlimit.memlock: unlimited
lxc.prlimit.nofile: 655360

```
# Logs
```txt
✓ Services are ready

  ★ Observability Stack Install Complete! ★

→ OTel Demo:
  → Web Store:             http://localhost:8080/
  → Load Generator UI:     http://localhost:8080/loadgen/
  → Feature Flags UI:      http://localhost:8080/feature

Other Services:
  → Prometheus:            http://localhost:9090
  → OpenSearch API:        https://localhost:9200
  → Weather Agent:         http://localhost:8000
  → Travel Planner:        http://localhost:8003

Useful Commands:
  # View logs
  cd /root/observability-stack && docker compose logs -f

  # Stop services
  cd /root/observability-stack && docker compose down

  # Stop and remove data
  cd /root/observability-stack && docker compose down -v

Send Telemetry:
  OTLP gRPC  → localhost:4317  (OpenTelemetry SDK default)
  OTLP HTTP  → localhost:4318  (Strands SDK, HTTP-based exporters)

  # Set environment variables for your application:
  export OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4317  # gRPC (most SDKs)
  export OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318  # HTTP/protobuf

Next Steps:
  1. Learn more at https://observability.opensearch.org
  2. For support, open an issue at https://github.com/opensearch-project/observability-stack/issues

→ UI:        OpenSearch Dashboards  http://localhost:5601
           Username: admin  Password: My_password_123!@#

```

```txt
[1/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 3% ✓ cortexproject/cortex:v1.18.1:v1.18.1
[2/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 6% ✓ ghcr.io/open-feature/flagd:v0.12.9:v0.12.9
[3/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 9% ✓ ghcr.io/open-telemetry/demo:2.2.0-accountingcounting
[4/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 12% ✓ ghcr.io/open-telemetry/demo:2.2.0-ad2.2.0-ad
[5/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 16% ✓ ghcr.io/open-telemetry/demo:2.2.0-cart2.0-cart
[6/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 19% ✓ ghcr.io/open-telemetry/demo:2.2.0-checkoutcheckout
[7/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 22% ✓ ghcr.io/open-telemetry/demo:2.2.0-currencycurrency
[8/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 25% ✓ ghcr.io/open-telemetry/demo:2.2.0-email.0-email
[9/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 29% ✓ ghcr.io/open-telemetry/demo:2.2.0-flagd-uiflagd-ui
[10/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 32% ✓ ghcr.io/open-telemetry/demo:2.2.0-fraud-detectionetection
[11/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 35% ✓ ghcr.io/open-telemetry/demo:2.2.0-frontendfrontend
[12/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 38% ✓ ghcr.io/open-telemetry/demo:2.2.0-frontend-proxynd-proxy
[13/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 41% ✓ ghcr.io/open-telemetry/demo:2.2.0-image-providerprovider
[14/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 45% ✓ ghcr.io/open-telemetry/demo:2.2.0-kafka.0-kafka
[15/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 48% ✓ ghcr.io/open-telemetry/demo:2.2.0-llm.2.0-llm
[16/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 51% ✓ ghcr.io/open-telemetry/demo:2.2.0-load-generatorenerator
[17/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 54% ✓ ghcr.io/open-telemetry/demo:2.2.0-payment-payment
[18/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 58% ✓ ghcr.io/open-telemetry/demo:2.2.0-product-catalog-catalog
[19/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 61% ✓ ghcr.io/open-telemetry/demo:2.2.0-product-reviews-reviews
[20/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 64% ✓ ghcr.io/open-telemetry/demo:2.2.0-quote.0-quote
[21/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 67% ✓ ghcr.io/open-telemetry/demo:2.2.0-recommendationendation
[22/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 70% ✓ ghcr.io/open-telemetry/demo:2.2.0-shippingshipping
[23/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 74% ✓ opensearchstaging/opensearch-dashboards:3.9.0ds:3.9.0
[24/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 77% ✓ opensearchstaging/opensearch:3.9.1ch:3.9.1
[25/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 80% ✓ otel/opentelemetry-collector-contrib:0.156.0:0.156.0
[26/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 83% ✓ postgres:17.6res:17.6
[27/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 87% ✓ prom/alertmanager:v0.27.0:v0.27.0
[28/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 90% ✓ prometheuscommunity/elasticsearch-exporter:v1.10.0:v1.10.0
[29/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 93% ✓ python:3.11-alpine1-alpine
[30/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 96% ✓ sgguruda62324/opensearch-data-prepper:2.16.0-SNAPSHOT-rc1SHOT-rc1
[31/31] [▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒▒] 100% ✓ valkey/valkey:9.0.1-alpine3.23pine3.23

```


```txt
curl -i -X POST http://observability.home:4318/v1/logs \
  -H "Content-Type: application/json" \
  -d '{
    "resourceLogs": [{
      "resource": {
        "attributes": [
          { "key": "service.name", "value": { "stringValue": "curl-test" } }
        ]
      },
      "scopeLogs": [{
        "scope": { "name": "manual-test" },
        "logRecords": [{
          "timeUnixNano": "'$(date +%s)'000000000",
          "severityNumber": 9,
          "severityText": "INFO",
          "body": { "stringValue": "hello from curl" }
        }]
      }]
    }]
  }'
```