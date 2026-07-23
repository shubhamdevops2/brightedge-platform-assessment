# data-sync Helm Chart

## Overview
Helm chart for the data-sync FastAPI microservice. Deploys to Kubernetes with Redis caching, Prometheus metrics, and environment-specific configuration.

## Prerequisites
- Helm 3.x
- kubectl
- kustomize

## Install

> Note: Namespace and Redis must be pre-provisioned in the target environment. Redis is assumed to be deployed separately (e.g. via Bitnami Redis subchart).

### Staging
```bash
helm upgrade --install data-sync ./helm/charts/data-sync \
  -f ./helm/charts/data-sync/values.staging.yaml \
  -n staging
```

### Production (via Kustomize)
```bash
helm template data-sync ./helm/charts/data-sync \
  -f ./helm/charts/data-sync/values.production.yaml \
  > standard/data-sync/production/base.yaml

kustomize build standard/data-sync/production/ | kubectl apply -n production -f -
```

## Secrets
REDIS_PASSWORD is intentionally empty in values files. Pass at deploy time via CI/CD secrets:
```bash
helm upgrade --install data-sync ./helm/charts/data-sync \
  --set secret.redisPassword=$REDIS_PASSWORD \
  -n staging
```
This ensures the password is never committed to Git and is always injected at deploy time.

## Validation

### helm lint
```bash
$ helm lint ./helm/charts/data-sync
==> Linting ./helm/charts/data-sync
[INFO] Chart.yaml: icon is recommended
1 chart(s) linted, 0 chart(s) failed
```

### helm template (staging)
```bash
$ helm template data-sync ./helm/charts/data-sync \
  -f ./helm/charts/data-sync/values.staging.yaml
```
Output: Valid Kubernetes manifests generated for all resources — Deployment (2 replicas), Service, HPA, ConfigMap, Secret, PDB, ServiceMonitor.

### kustomize build (production)
```bash
$ kustomize build standard/data-sync/production/
```
Output: Valid Kubernetes manifests with topologySpreadConstraints and SECRET_CHECKSUM annotation injected on pod template.

## Real-world Shortcuts
- Placeholder image `tiangolo/uvicorn-gunicorn-fastapi:python3.11` used — replace with actual data-sync image in production.
- SECRET_CHECKSUM annotation is currently set to "placeholder" and has no functional effect in this setup. It would become useful if secrets were managed outside Helm (e.g. via Vault or External Secrets Operator), where a CD pipeline could inject the sha256 hash of the secret to trigger pod rollouts automatically. In our current flow, any secret change requires a `helm upgrade` which already triggers a rollout — whether passing via `--set secret.redisPassword=...` or updating values files directly — making this annotation redundant.

## Smoke Testing (minikube)
Smoke tested on minikube v1.38.1. Two known limitations observed:

**1. Readiness probe failure (staging)**
Placeholder image does not expose a `/health` endpoint. The actual data-sync FastAPI app will expose this endpoint.

**2. topologySpreadConstraint (production)**
Production pods remained `Pending` on minikube — minikube is a single node cluster and does not have `topology.kubernetes.io/zone` labels. On GCP GKE, nodes span multiple zones so this constraint works as intended.