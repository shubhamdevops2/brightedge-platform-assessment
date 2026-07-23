# DESIGN.md

## 1. Scaling Strategy

### Problem

The existing CPU-based HPA introduces roughly 90 seconds of scale-out lag. CPU is a lagging indicator for FastAPI — async endpoints handle many concurrent requests at low CPU utilization, meaning the HPA reacts too late.

### Solution

**Replace CPU-only HPA with KEDA.** KEDA polls Prometheus every 3 seconds instead of HPA's default 15-30 seconds. The primary scaling trigger is RPS (`http_requests_total`), supported by P95 and P99 latency as early warning signals, `redis_connected_clients` as a connection spike indicator, and CPU/memory as fallback safety nets.

An important constraint: scale only when both RPS and latency breach thresholds simultaneously. If RPS is normal but latency is high, the cause is an application bug — scaling would create an infinite loop of failing pods hitting maxReplicas. In that case, alert oncall instead.

```
RPS high + latency high  →  scale out (traffic spike)
RPS normal + latency high  →  alert oncall, do not scale (app bug)
```

**Predictive pre-warming** eliminates reactive lag entirely for known traffic patterns. At Dream11, our team built a predictive autoscaling system using LightGBM and Isolation Forest, polling Thanos every 60 seconds to forecast traffic and pre-scale before bursts arrived. The same pattern applies here using KEDA cron triggers — pre-scale at 8:45am before a known 9am peak, so pods are ready before traffic arrives.

**Pod startup time** is reduced through three changes: switching to a slim base image (`python:3.11-slim` at ~150MB vs 1.1GB) cuts image pull time on new nodes by ~25 seconds; pre-compiling Python bytecode at build time (`python -m compileall`) means pods skip runtime compilation on cold start, saving 2-4 seconds per pod; and reducing readiness probe delays from 15s to 3s means pods join the load balancer sooner.

**HPA behaviour** is tuned for immediate scale-up (`stabilizationWindowSeconds: 0`) and conservative scale-down (300 second window) to avoid thrashing. A high `PriorityClass` ensures data-sync pods are scheduled before lower-priority workloads like batch jobs during node pressure.

Combined, these changes bring scale-out lag from ~90 seconds to ~21 seconds. With predictive scaling, known traffic patterns see effectively 0 seconds of lag.

**Trade-offs:** KEDA adds an operator to maintain. Slim images make production debugging harder. Aggressive scale-up increases cost during false spikes.

---

## 2. Workload Isolation

### Problem

On shared GKE nodes, data-sync competes for CPU with ClickHouse analytics pods, causing unpredictable latency. The goal is isolation on shared nodes first — dedicated pools are the escalation path, not the default.

### Solution

**Layer 1 — CPU Pinning.** Setting `cpu-manager-policy=static` on the node pool and giving data-sync Guaranteed QoS (where `limit == request` with integer CPU values) causes the kernel to pin exclusive physical cores to each pod. ClickHouse cannot steal these cores — contention is eliminated at the hardware level without needing a dedicated pool.

**Layer 2 — Scheduling separation** uses three primitives in escalation order:

```
1. required nodeAffinity      →  data-sync must land on high-cpu tier nodes
2. preferred podAntiAffinity  →  bias away from ClickHouse, fallback allowed on burst
3. PriorityClass preemption   →  if node is full, ClickHouse pods evicted for data-sync
```

Node affinity is `required` to hard-steer data-sync to the correct node tier. Pod anti-affinity is `preferred` (not required) so that during a traffic burst, scale-out is never blocked when every node happens to run ClickHouse — PriorityClass handles eviction in that case. Note that `required` nodeAffinity alone does not make the pool dedicated — only a taint does. Without a taint, ClickHouse can still land on high-CPU nodes.

For an additional layer of soft isolation without full dedication, a taint (`dedicated=data-sync:NoSchedule`) with a matching toleration on data-sync means only pods that explicitly tolerate the taint can land on those nodes — ClickHouse would be excluded. This stops short of a fully dedicated pool but adds a strong scheduling filter.

**Layer 3 — ResourceQuota on the analytics namespace** caps ClickHouse's total CPU and memory footprint so it cannot balloon and starve the shared pool. This is governance, not runtime isolation — it prevents ClickHouse from over-provisioning but does not help once two pods are already co-located on a node (that is Layer 1's job).

**When to reach for dedicated node pools:** escalate only when CPU pinning still leaves noisy latency due to memory bandwidth or cache contention, when data-sync needs a different machine type (compute-optimized C-series on GCP), or when compliance requires hard tenancy separation.

**Trade-offs:** Guaranteed QoS reduces bin-packing flexibility. Required nodeAffinity means data-sync goes Pending if the tier fills before cluster autoscaler provisions a new node. ResourceQuota requires coordination with the ClickHouse team.

---

## 3. Zero-Downtime Secret Rotation

### Problem

REDIS_PASSWORD must rotate every 90 days without restarting all pods simultaneously, which would cause a connection storm.

### Proactive Monitoring

A daily Jenkins job checks secret age. From day 75, a Slack alert fires every day with days remaining until expiry — giving the team 15 days to plan the rotation window.

### Rotation Approach — Temporary Redis Instance

The safest approach provisions a temporary Redis instance with the new password, migrates traffic to it, then decommissions the old one. The entire rotation is scheduled during off-peak hours to minimise the impact of the cache miss window during key export/import.


```
Old Redis (old password) ──────────────────── running
                                  |
                          Export RDB snapshot
                                  |
Temp Redis (new password) ← Import RDB snapshot
                                  |
                     Update K8s Secret (new DNS + password)
                                  |
                    Delete one pod → verify secret via logs
                                  |
                   Rolling restart (maxSurge:1, maxUnavailable:0)
                   Pause mid-rollout → verify → resume
                                  |
                      All pods on new Redis → stable
                                  |
              [Optional] Rotate old Redis password → rollout restart
                         to move back. Skip if temp Redis retained.
```


**Blue-Green alternative:** if a full blue-green environment exists, Redis-blue serves current traffic while Redis-green (new password) is prepared with imported keys. Traffic is switched at the Ingress level — same key import trade-off applies.

**Trade-offs:** Temporary Redis incurs extra cost during transition. Keys written between export and import are lost — acceptable for a cache layer. Blue-Green doubles infrastructure cost but enables instant traffic switch.

### Verification

After rotation, confirm via `kubectl exec` that pods carry the new secret, check Redis connectivity from inside the pod, and monitor Prometheus for zero 5xx errors and normal P99 latency before closing the change window.