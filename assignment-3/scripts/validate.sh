#!/usr/bin/env bash
# DSO202 Assignment 3 -- every check that needs no cluster, for every environment.
# Any failure exits non-zero, so this is what a CI pipeline would run.
# helm lint alone is not enough: it only warns about a missing required value,
# so each environment is also rendered.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHART="$ROOT/helm/task-tracker"

for ENV in dev prod; do
  echo "== kustomize: $ENV"
  kubectl kustomize "$ROOT/kustomize/overlays/$ENV" > /dev/null
  echo "ok"

  echo "== helm: $ENV"
  helm lint "$CHART" -f "$ROOT/helm/environments/$ENV.yaml" | tail -1
  helm template "task-tracker-$ENV" "$CHART" -n "dso202-a3-helm-$ENV" \
    -f "$ROOT/helm/environments/$ENV.yaml" > /dev/null
  echo "ok"
done

echo "== constraints on rendered output"
RENDERED="$(for ENV in dev prod; do
  kubectl kustomize "$ROOT/kustomize/overlays/$ENV"
  echo ---
  helm template "task-tracker-$ENV" "$CHART" -n "dso202-a3-helm-$ENV" -f "$ROOT/helm/environments/$ENV.yaml"
  echo ---
done)"
if echo "$RENDERED" | grep -E '^\s+image:' | grep -v ':1\.0"\?$' | grep -v 'busybox:1.37'; then
  echo "FAIL: an image is not pinned to :1.0"; exit 1
fi
if echo "$RENDERED" | grep -E 'type: *(NodePort|LoadBalancer)'; then
  echo "FAIL: a Service is exposed outside the Ingress"; exit 1
fi
echo "ok: all images pinned, no NodePort or LoadBalancer"
