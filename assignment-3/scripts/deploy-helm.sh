#!/usr/bin/env bash
# Create the out-of-chart Secrets, then install or upgrade the release.
# Every value comes from a version-controlled file, never from --set.
# Usage:  bash scripts/deploy-helm.sh dev|prod
set -euo pipefail

ENV="${1:?usage: deploy-helm.sh dev|prod}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NS="dso202-a3-helm-$ENV"
TLS_DIR="$ROOT/kustomize/overlays/dev/tls"

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
kubectl -n "$NS" create secret generic task-tracker-secret \
  --from-env-file="$ROOT/kustomize/base/secrets/db-credentials.env" \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl -n "$NS" create secret tls tasktracker-tls \
  --cert="$TLS_DIR/tls.crt" --key="$TLS_DIR/tls.key" \
  --dry-run=client -o yaml | kubectl apply -f -

helm upgrade --install "task-tracker-$ENV" "$ROOT/helm/task-tracker" \
  --namespace "$NS" \
  -f "$ROOT/helm/environments/$ENV.yaml" \
  --wait --timeout 5m --rollback-on-failure
