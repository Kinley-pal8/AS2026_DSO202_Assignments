#!/usr/bin/env bash
# Render, show the diff, apply, wait: the safe Kustomize sequence.
# Usage:  bash scripts/deploy-kustomize.sh dev|prod
set -euo pipefail

ENV="${1:?usage: deploy-kustomize.sh dev|prod}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OVERLAY="$ROOT/kustomize/overlays/$ENV"
NS="dso202-a3-kz-$ENV"

echo ">> rendered objects:"
kubectl kustomize "$OVERLAY" | grep -c '^kind:'
if kubectl get namespace "$NS" >/dev/null 2>&1; then
  echo ">> changes against the cluster:"
  kubectl diff -k "$OVERLAY" | grep -E '^[-+]{3} ' || echo "none"
else
  echo ">> first deployment: namespace $NS does not exist yet, so there is nothing to diff"
fi
kubectl apply -k "$OVERLAY"
for WORKLOAD in statefulset/db deploy/backend deploy/frontend deploy/dbbackup-operator; do
  kubectl -n "$NS" rollout status "$WORKLOAD" --timeout=180s
done
