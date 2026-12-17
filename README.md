# Kong Gateway Platform Lab

A hands-on, mini version of a **managed API gateway platform**: Kong Gateway on
Kubernetes, serving multiple tenants, with SLO-based alerting, a Go onboarding
tool, chaos testing and a blameless post-mortem.

Built to practise the work of an SRE on a managed-gateway product: platform
reliability **and** repeatable customer onboarding.

## Architecture

```
        client (curl) --> localhost:8000
                              |
                  +-----------v------------+
                  |  Kong Gateway (x2)     |   DB-less + Kong Ingress Controller
                  |  plugins: key-auth,    |
                  |  rate-limiting,        |
                  |  prometheus (global)   |
                  +---+--------+--------+--+
                      |        |        |
               customer-a  customer-b  customer-c     one namespace per tenant
               (basic)     (open)      (pro)

  Prometheus  <-- scrapes Kong metrics (ServiceMonitor)
  Grafana     <-- dashboards + per-tenant SLO queries
  PrometheusRule: 99.9% SLO, multi-window burn-rate alerts
  Terraform   --> kind cluster, Kong (Helm), kube-prometheus-stack (Helm)
  Go CLI      --> onboards a new tenant in one command
```

## Stack

Terraform · kind (Kubernetes) · Helm · Kong Gateway 3.9 · Kong Ingress Controller ·
Prometheus · Grafana · PromQL · Go · Bash

## What it demonstrates

| Area | Implementation |
|---|---|
| Infrastructure as code | 3-node kind cluster, Kong and monitoring installed by Terraform (`infra/`) |
| API gateway | Kong in DB-less mode, 2 replicas, routes from Kubernetes Ingress |
| Multi-tenancy | Namespace per tenant, key-auth, plan-based rate limits |
| Observability | Kong Prometheus plugin, ServiceMonitor, Grafana dashboard 7424 |
| SLOs | 99.9% availability per tenant (5xx only), recording rules over 5m/30m/1h/6h |
| Alerting | Multi-window burn-rate alerts: 14.4x (page) and 6x (ticket) |
| Automation | `tools/onboard`: Go CLI that onboards a tenant (namespace, route, API key, plan) |
| Resilience | Chaos tests: gateway pod loss, bad deploy + rollback, noisy neighbour |
| Incident response | Blameless post-mortem in `docs/postmortems/` |

## Repository layout

```
infra/                 Terraform: cluster, Kong, monitoring (+ Helm values)
k8s/                   Tenants, Kong plugins, Prometheus plugin, SLO rules
tools/onboard/         Go onboarding CLI
docs/postmortems/      Incident write-ups
```

## Quick start

Prerequisites: Docker, kind, kubectl, Helm, Terraform, Go (Linux host).

```bash
# Host kernel settings kind needs (persisted across reboots)
printf "fs.inotify.max_user_watches = 524288\nfs.inotify.max_user_instances = 512\n" | sudo tee /etc/sysctl.d/99-kind.conf
sudo sysctl --system
sudo modprobe nf_conntrack br_netfilter

# Cluster + Kong + monitoring
cd infra && terraform init && terraform apply

# Tenants, plugins, metrics, SLO rules
kubectl apply -f ../k8s/

# Test
curl -i http://localhost:8000/customer-b                                     # 200
curl -i http://localhost:8000/customer-a                                     # 401 (no key)
curl -i -H "apikey: customer-a-demo-key" http://localhost:8000/customer-a    # 200
```

### Onboard a new tenant

```bash
cd tools/onboard && go build -o onboard . && cd ../..
./tools/onboard/onboard -customer customer-d -plan pro -apply
```

### Observe

```bash
kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80                       # Grafana
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090  # Prometheus alerts
```

Per-tenant request rate (PromQL):

```
sum(rate(kong_http_requests_total[1m])) by (exported_service, code)
```

## SLO design

- **SLI:** share of a tenant's requests that are not 5xx. 4xx (401, 404, 429)
  are client errors and are excluded.
- **SLO:** 99.9% over 30 days, so the error budget is 0.1%.
- **Fast burn (page):** error ratio > 14.4x budget over 1h **and** 5m (`for: 2m`).
- **Slow burn (ticket):** error ratio > 6x budget over 6h **and** 30m (`for: 15m`).
- Validated by scaling a tenant's backend to 0: Kong returned 503, the fast-burn
  alert fired for that tenant only, and cleared after recovery.

## Lessons learned

- Prometheus renames a scraped `service` label to `exported_service` when it
  collides with the target label, which matters for per-tenant queries.
- Liveness probes that are too aggressive restart slow-starting apps in a loop;
  use generous delays or a `startupProbe`.
- After node restarts, verify recovery bottom-up: kube-proxy, then CNI, then DNS,
  then apps. See `docs/postmortems/`.
- Local rate limiting counts per gateway pod; use a shared store (Redis) for exact
  cluster-wide limits.

> Lab project. Demo credentials in this repo are for local use only.
