#!/usr/bin/env bash
# DSO202 Assignment 3 -- prepare a cluster and the local-only material. Idempotent.
#
# Usage:  bash scripts/setup.sh          # uses the kind cluster dso202-a3
#         CLUSTER=dso202 bash scripts/setup.sh
#
#   1. create/reuse a kind cluster from ../kind-cluster.yaml (Ingress ports)
#   2. build images if absent, load them into the cluster
#   3. install ingress-nginx
#   4. generate the gitignored credentials file and TLS certificate
#   5. install the DbBackup CRD once for the whole cluster
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"      # .../assignment-3
REPO_ROOT="$(cd "$ROOT/.." && pwd)"           # shared images/, kind-cluster.yaml
CLUSTER="${CLUSTER:-dso202-a3}"
INGRESS_NGINX_VERSION=controller-v1.11.3
CRED_FILE="$ROOT/kustomize/base/secrets/db-credentials.env"

# 1. cluster ------------------------------------------------------------------
if kind get clusters | grep -qx "$CLUSTER"; then
  echo ">> kind cluster '$CLUSTER' already exists"
else
  echo ">> creating kind cluster '$CLUSTER'"
  kind create cluster --name "$CLUSTER" --config "$REPO_ROOT/kind-cluster.yaml"
fi
kind export kubeconfig --name "$CLUSTER"

# 2. images -------------------------------------------------------------------
build_if_absent() {   # build_if_absent <image> <build-context>
  docker image inspect "$1" >/dev/null 2>&1 || docker build -t "$1" "$2"
}
build_if_absent sarojsanyasi/dso202-db:1.0       "$REPO_ROOT/images/db"
build_if_absent sarojsanyasi/dso202-backend:1.0  "$REPO_ROOT/images/backend"
build_if_absent sarojsanyasi/dso202-frontend:1.0 "$REPO_ROOT/images/frontend"
build_if_absent dso202/dbbackup-operator:1.0     "$REPO_ROOT/assignment-2/operator"
echo ">> loading images into the cluster"
kind load docker-image --name "$CLUSTER" \
  sarojsanyasi/dso202-db:1.0 sarojsanyasi/dso202-backend:1.0 \
  sarojsanyasi/dso202-frontend:1.0 dso202/dbbackup-operator:1.0

# 3. ingress controller -------------------------------------------------------
if kubectl get ns ingress-nginx >/dev/null 2>&1; then
  echo ">> ingress-nginx already installed"
else
  echo ">> installing ingress-nginx ($INGRESS_NGINX_VERSION)"
  kubectl apply -f "https://raw.githubusercontent.com/kubernetes/ingress-nginx/${INGRESS_NGINX_VERSION}/deploy/static/provider/kind/deploy.yaml"
fi
kubectl wait --namespace ingress-nginx --for=condition=Ready pod \
  --selector=app.kubernetes.io/component=controller --timeout=180s

# 4. local-only material ------------------------------------------------------
if [ ! -f "$CRED_FILE" ] || grep -q 'change-me' "$CRED_FILE"; then
  echo ">> generating a random database password (gitignored)"
  PASSWORD="$(openssl rand -hex 16)"
  sed "s/change-me/$PASSWORD/; /^#/d" "$CRED_FILE.example" > "$CRED_FILE"
fi

TLS_DIR="$ROOT/kustomize/overlays/dev/tls"
if ! openssl x509 -in "$TLS_DIR/tls.crt" -noout -ext subjectAltName 2>/dev/null | grep -q '\*.dso202.local'; then
  echo ">> generating a self-signed wildcard certificate (gitignored)"
  mkdir -p "$TLS_DIR" "$ROOT/kustomize/overlays/prod/tls"
  openssl req -x509 -nodes -newkey rsa:2048 -days 365 \
    -keyout "$TLS_DIR/tls.key" -out "$TLS_DIR/tls.crt" \
    -subj "/CN=*.dso202.local" -addext "subjectAltName=DNS:*.dso202.local" 2>/dev/null
  cp "$TLS_DIR/tls.key" "$TLS_DIR/tls.crt" "$ROOT/kustomize/overlays/prod/tls/"
fi

# 5. CRD ----------------------------------------------------------------------
kubectl apply -k "$ROOT/kustomize/crds"
kubectl wait --for=condition=Established crd/dbbackups.dso202.io --timeout=60s

echo ">> ready: bash scripts/deploy-kustomize.sh dev|prod  or  bash scripts/deploy-helm.sh dev|prod"
