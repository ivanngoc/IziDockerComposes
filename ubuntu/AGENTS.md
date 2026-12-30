# ubuntu/ — Docker tooling for the WSL2 host

All-in-one observability-stack image + the network-gate helpers that make
Docker Desktop (WSL2) container IPs reachable from Windows.

## Files

| file | what |
|---|---|
| `otel.Dockerfile` | Single all-in-one image: OpenSearch 3.10.0 + Dashboards, Data Prepper, OTel Collector contrib 0.156.0, Cortex 1.18.1, Alertmanager 0.27.0, elasticsearch-exporter 1.10.0. Base `ubuntu:26.04`. Demos removed. No TLS anywhere (reverse-proxy level). Multi-stage: component binaries COPY'd from pinned upstream images, upstream configs fetched at build time from `opensearch-project/observability-stack` @ `STACK_REF` (pinned sha — bump deliberately). Entrypoint supervises all services (`spawn`-based). |
| `docker-compose.local.yml` | Runs the built `observability-stack:local`. Mounts `authorized_keys` + `sshd_config` read-only → ssh edits apply without a rebuild. |
| `docker-compose.gate.yml` | `ubuntu-gate`: ubuntu:26.04 bash container, static `172.28.0.10` on `custom_net` (172.28.0.0/16) — network gate/jump box. |
| `wsl-net-fix.sh` | Wires a veth pair (vhost0 <-> vdock0) across Docker Desktop's nested netns so container/bridge IPs are reachable from Windows. |
| `nft-forward-rule.py` | Pure-nftables (netlink, no deps) ACCEPT rules for vdock0 in dockerd's FORWARD chain. Run inside a host-netns container (see header). |
| `sshd_config` | Container sshd config: root login, password auth, pubkey auth. Baked into the image AND mounted ro by compose. |
| `authorized_keys` | Root's authorized keys (nchan ed25519 + rsa). Same bake + mount-ro treatment. |
| `READM.md` | Build/run quick commands. |

## Commands

```bash
# build (~5 min cold; incremental after the first)
docker build -f otel.Dockerfile -t observability-stack:local .

# run — conflicts with the old 7-container observability stack on
# 9200/5601/4317/... : stop that stack first
docker compose -f docker-compose.local.yml up -d
ssh root@localhost -p 2222          # root/root, or key from ./authorized_keys
curl -u admin:admin localhost:9200  # OpenSearch up?
```

## Ports (host side)

2222 ssh · 9200 OpenSearch · 5601 Dashboards · 4317/4318 OTLP gRPC/HTTP ·
21890/21892 Data Prepper · 9090 Cortex · 9093 Alertmanager ·
9114 elasticsearch-exporter · 8888 collector metrics · 9600 node stats

## Credentials

- OpenSearch / Dashboards: `admin` / `admin`
- ssh root: `root` / `root` (+ keys in `authorized_keys`)
- Datasource master key: `BTqK4Ytdz67La1kShIKV3Pu9` (override: `OPENSEARCH_DATASOURCE_MASTER_KEY`)

## Gotchas

- `ADD <codeload-url>` does NOT auto-extract the tarball (URL doesn't end in
  `.tar.gz`) — the Dockerfile uses `curl | tar` instead. Don't "simplify" it back.
- Bump `STACK_REF` (pinned sha near the top of `otel.Dockerfile`) on purpose,
  not via a moving branch head.
- Build emits `SecretsUsedInArgOrEnv` warnings ×2 — expected, no BuildKit
  secret backend in a single-image vApp.
- Git on Windows: LF→CRLF warnings on these files are normal.
- VCD target: image is destined for a vApp template (Capture VApp). Bind mounts
  are NOT captured — sshd config/keys are baked in too, so ssh survives the template.
- WSL2 nested netns: container IPs stay unreachable from Windows until
  `wsl-net-fix.sh` + `nft-forward-rule.py` have been applied.