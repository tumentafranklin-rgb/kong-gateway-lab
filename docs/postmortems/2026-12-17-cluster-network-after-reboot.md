# Post-mortem: Gateway and cluster DNS outage after node reboot

**Date:** 2026-12-17  **Severity:** SEV-2 (lab)  **Status:** Resolved
**Author:** Franklin Tumenta  **Format:** Blameless

## Summary
After the host VM was rebooted to add memory, Kong Gateway stopped accepting
traffic on localhost:8000, and later Grafana could not reach Prometheus.
Two root causes: kernel networking settings that were not persisted, and the
CNI (kindnet) keeping stale node IP addresses after the kind nodes restarted.

## Impact
- All tenants (customer-a, customer-b): gateway unreachable for ~3 minutes.
- Observability: cluster DNS between nodes broken for ~20 minutes, so Grafana
  could not query Prometheus (no dashboards, no SLO visibility).

## Timeline (EST, approximate)
- 14:30  VM rebooted (RAM 6 GB -> 12 GB, 2 -> 4 vCPUs); kind nodes restarted.
- 14:33  `curl localhost:8000` returns "Connection reset by peer". Detected manually.
- 14:34  kube-proxy CrashLoopBackOff on 2/3 nodes; one Kong pod and
         local-path-provisioner crash-looping (symptoms).
- 14:36  kube-proxy pods restarted -> gateway returns 200 again (mitigated).
- 14:40  inotify limits + nf_conntrack/br_netfilter modules persisted on the host.
- 15:30  Grafana -> Prometheus queries fail: DNS lookup i/o timeout.
- 15:40  DNS via Service IP and directly to a CoreDNS pod both time out ->
         pod network between nodes is broken, not just Service routing.
- 15:45  Found kindnet on kong-lab-worker2 reporting old IP 172.19.0.3
         (node's real IP 172.19.0.6). Node IPs changed on reboot.
- 15:47  Restarted kindnet -> cross-node pod traffic and DNS restored.
- 15:55  Restarted Kong, Grafana, Prometheus bottom-up. Fully resolved.

## Root causes
1. Host kernel settings (inotify limits, br_netfilter, nf_conntrack) were
   applied manually in the past and not persisted, so kube-proxy failed after reboot.
2. The kind node containers received new IPs on restart; kindnet kept routing
   with the old addresses, breaking pod-to-pod traffic across nodes.

## What went well
- Debugged layer by layer: nodes -> kube-proxy -> Service routing -> pod network -> DNS -> apps.
- Isolation tests (DNS via Service vs. directly to the CoreDNS pod) pinpointed the layer.
- All infrastructure was code (Terraform + manifests), so a full rebuild was available as a fallback.

## What went wrong
- Detection was manual: no alert fired because the gateway itself was unreachable.
- The first fix (kube-proxy) restored the gateway but hid the deeper CNI problem
  for ~1 hour. Recovery was declared before verifying cross-node traffic.

## Action items
| # | Action | Type |
|---|---|---|
| 1 | Persist sysctl + kernel modules in /etc/sysctl.d and /etc/modules-load.d | Done |
| 2 | Add a synthetic probe (blackbox exporter) for localhost:8000 with an alert | Detect |
| 3 | Post-reboot runbook: restart kube-proxy -> kindnet -> CoreDNS -> apps, then verify DNS from a test pod | Mitigate |
| 4 | Shut down the VM cleanly instead of suspending it (suspend also caused clock drift) | Prevent |
| 5 | Add a "cluster DNS works" check to the recovery checklist before declaring resolved | Process |

## Lessons
- Fix the cause, not just the first symptom; verify recovery end to end.
- "It's always DNS": test DNS through the Service and directly to the pod to find the broken layer.
