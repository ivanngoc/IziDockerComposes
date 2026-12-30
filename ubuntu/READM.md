# Summary

```bash
docker build -f otel.Dockerfile -t observability-stack:local .
```

```bash
docker compose -f docker-compose.local.yml up -d
ssh root@localhost -p 2222   # root/root or key: ./authorized_keys
```
