#!/usr/bin/env bash
# DSO202 Assignment 3 -- live evidence capture. Deploys all four stacks, proves
# each still does everything Assignment 2 did, then exercises what the two
# tools add. Writes evidence/assignment3-transcript.txt. Run after setup.sh.
#
# It deletes Pods and whole environments, so it refuses to run anywhere except
# the Assignment 3 cluster. Afterwards kz-prod and helm-prod are left running.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHART="$ROOT/helm/task-tracker"
ENVS="$ROOT/helm/environments"
EVIDENCE="$ROOT/evidence/assignment3-transcript.txt"
WORK="$(mktemp -d)"
APP_ENV="$ROOT/kustomize/base/config/app.env"
trap 'cp "$WORK/app.env.orig" "$APP_ENV" 2>/dev/null; rm -rf "$WORK"' EXIT

[ "$(kubectl config current-context)" = "kind-dso202-a3" ] || {
  echo "refusing to run: current context is not kind-dso202-a3"; exit 1; }

hr()  { printf '\n============================================================\n%s\n============================================================\n' "$1"; }
run() { echo "\$ $*"; "$@" 2>&1; echo; }

curl_host() {   # curl_host <host> <path> [curl options]
  local host="$1" path="$2"; shift 2
  curl -sk --max-time 10 --resolve "$host:8443:127.0.0.1" "$@" "https://$host:8443$path"
}

build_kubeconfig() {   # build_kubeconfig <name> <token> <namespace>
  local kc="$WORK/$1.kubeconfig" server
  server=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
  kubectl config view --minify --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d > "$WORK/ca.crt"
  kubectl --kubeconfig="$kc" config set-cluster k --server="$server" --certificate-authority="$WORK/ca.crt" --embed-certs=true >/dev/null
  kubectl --kubeconfig="$kc" config set-credentials "$1" --token="$2" >/dev/null
  kubectl --kubeconfig="$kc" config set-context c --cluster=k --user="$1" --namespace="$3" >/dev/null
  kubectl --kubeconfig="$kc" config use-context c >/dev/null
  echo "$kc"
}

# Everything Assignment 2 proved, repeated against one stack.
check_stack() {   # check_stack <namespace> <app host> <status host>
  local ns="$1" host="$2" status="$3" pod token kc phase job i

  echo "# StatefulSet: the replacement Pod keeps the name db-0"
  kubectl -n "$ns" delete pod db-0
  kubectl -n "$ns" rollout status statefulset/db --timeout=120s
  kubectl -n "$ns" rollout status deploy/backend --timeout=120s
  kubectl -n "$ns" get pod db-0 --no-headers
  kubectl -n "$ns" get pvc --no-headers
  for i in $(seq 1 30); do
    [ "$(curl_host "$status" /api/status -o /dev/null -w '%{http_code}')" = 200 ] && break
    sleep 2
  done

  echo "# Ingress: path routing, second virtual host, TLS"
  echo "/         -> $(curl_host "$host" / | grep -io '<title>[^<]*' | head -1)"
  echo "/api      -> $(curl_host "$host" /api/tasks | cut -c1-70)"
  echo "2nd host  -> $(curl_host "$status" /api/status)"
  echo "TLS       -> $(curl_host "$host" / -v 2>&1 | grep -E 'subject:' | sed 's/^[* ]*//')"

  echo "# RBAC: real allow/deny through token-only kubeconfigs"
  pod=$(kubectl -n "$ns" get pod -l tier=backend -o jsonpath='{.items[0].metadata.name}')
  token=$(kubectl -n "$ns" exec "$pod" -- cat /var/run/secrets/kubernetes.io/serviceaccount/token)
  kc=$(build_kubeconfig backend-sa "$token" "$ns")
  echo "backend-sa get pods:   $(kubectl --kubeconfig="$kc" get pods 2>&1 | tail -1 | cut -c1-70)"
  kc=$(build_kubeconfig viewer "$(kubectl -n "$ns" create token viewer)" "$ns")
  echo "viewer get pods:       $(kubectl --kubeconfig="$kc" get pods --no-headers 2>&1 | wc -l) pods listed (Role)"
  echo "viewer get nodes:      $(kubectl --kubeconfig="$kc" get nodes --no-headers 2>&1 | wc -l) nodes listed (ClusterRole)"
  echo "viewer get quota:      $(kubectl --kubeconfig="$kc" get resourcequota --no-headers 2>&1 | cut -c1-30) (aggregated ClusterRole)"
  echo "viewer get secret:     $(kubectl --kubeconfig="$kc" get secret task-tracker-secret 2>&1 | tail -1 | cut -c1-70)"

  echo "# Operator: a DbBackup reconciles to a real pg_dump Job"
  kubectl -n "$ns" delete dbbackup demo-backup --ignore-not-found >/dev/null
  sed '/^ *namespace:/d' "$ROOT/../assignment-2/operator/config/samples/dbbackup-sample.yaml" | kubectl -n "$ns" apply -f -
  for i in $(seq 1 60); do
    phase=$(kubectl -n "$ns" get dbbackup demo-backup -o jsonpath='{.status.phase}' 2>/dev/null)
    case "$phase" in Succeeded|Failed) break ;; esac
    sleep 1
  done
  job=$(kubectl -n "$ns" get dbbackup demo-backup -o jsonpath='{.status.jobName}')
  echo "phase=$phase job=$job"
  kubectl -n "$ns" logs "job/$job" 2>&1 | tail -1
}

{
hr "CLEAN SLATE"
kubectl delete -k "$ROOT/kustomize/overlays/dev" --ignore-not-found >/dev/null 2>&1
kubectl delete -k "$ROOT/kustomize/overlays/prod" --ignore-not-found >/dev/null 2>&1
for ENV in dev prod; do
  helm uninstall "task-tracker-$ENV" -n "dso202-a3-helm-$ENV" --wait >/dev/null 2>&1
  kubectl delete namespace "dso202-a3-helm-$ENV" "dso202-a3-kz-$ENV" --ignore-not-found --wait=true >/dev/null 2>&1
done
echo "all four stacks removed"

hr "CONTEXT"
run kubectl config current-context
run helm version --short
run kubectl version --client
run kubectl get nodes

hr "1. OFFLINE VALIDATION (no cluster needed)"
bash "$ROOT/scripts/validate.sh"

hr "2. HELM VALIDATION: each check catches a different mistake"
echo "# no environment file: required stops rendering with the chart's own message"
helm template x "$CHART" 2>&1 | head -1
echo
echo "# helm lint on the same chart only warns, and exits 0"
helm lint "$CHART" 2>&1 | tail -1; echo "exit code: ${PIPESTATUS[0]}"
echo
echo "# an unquoted tag is a YAML number: the schema stops ':1' reaching the cluster"
printf 'images:\n  backend:\n    tag: 1.0\n' > "$WORK/float.yaml"
helm template x "$CHART" -f "$ENVS/dev.yaml" -f "$WORK/float.yaml" 2>&1 | head -3
echo
echo "# the latest tag and other out-of-range values, all reported at once"
helm template x "$CHART" -f "$ENVS/dev.yaml" --set images.backend.tag=latest \
  --set backend.replicaCount=0 --set environment=staging 2>&1 | head -5
echo
echo "# layering env files is not switching: this render says environment=dev but keeps prod's sizing"
helm template x "$CHART" -f "$ENVS/prod.yaml" -f "$ENVS/dev.yaml" -s templates/backend.yaml \
  | grep -E 'environment: |replicas:|cpu: 800m' | sort -u
echo
echo "# a misspelled Kubernetes field passes lint and render; only the API server rejects it"
cp -r "$CHART" "$WORK/broken"
sed -i 's/^  replicas: {{ .Values.frontend.replicaCount }}/  replica: {{ .Values.frontend.replicaCount }}/' "$WORK/broken/templates/frontend.yaml"
helm lint "$WORK/broken" -f "$ENVS/dev.yaml" | tail -1
helm template task-tracker-dev "$WORK/broken" -f "$ENVS/dev.yaml" --skip-tests > "$WORK/broken.yaml" && echo "helm template: rendered without error"
kubectl apply --dry-run=server -n default -f "$WORK/broken.yaml" 2>&1 | grep -iE 'unknown field|strict' | cut -c1-120
echo
echo "# the unbroken render passes the same server-side check"
helm template task-tracker-dev "$CHART" -f "$ENVS/dev.yaml" --skip-tests \
  | kubectl apply --dry-run=server -n default -f - 2>&1 | grep -c 'server dry run'

hr "3. KUSTOMIZE: base + thin overlays"
echo "# rendered object counts"
for ENV in dev prod; do echo "$ENV: $(kubectl kustomize "$ROOT/kustomize/overlays/$ENV" | grep -c '^kind:')"; done
echo
echo "# what prod changes relative to dev (the overlay IS this diff)"
diff <(kubectl kustomize "$ROOT/kustomize/overlays/dev" | sed 's/kz-dev/kz-ENV/g; s/: dev$/: ENV/') \
     <(kubectl kustomize "$ROOT/kustomize/overlays/prod" | sed 's/kz-prod/kz-ENV/g; s/: prod$/: ENV/') \
  | grep -E '^[<>]' | grep -vE 'tasktracker-tls|tls\.(crt|key)' | cut -c1-90
echo
bash "$ROOT/scripts/deploy-kustomize.sh" dev
bash "$ROOT/scripts/deploy-kustomize.sh" prod
run kubectl get pods,pvc,ingress -n dso202-a3-kz-prod -L tier

hr "4. HELM: install both releases"
bash "$ROOT/scripts/deploy-helm.sh" dev | grep -vE '^(  |$)|^Prereq|^Check|^Open|^Trigger'
bash "$ROOT/scripts/deploy-helm.sh" prod | grep -vE '^(  |$)|^Prereq|^Check|^Open|^Trigger'
run helm list -A
run kubectl get pods,pvc,ingress -n dso202-a3-helm-prod -L tier
run helm test task-tracker-prod -n dso202-a3-helm-prod --timeout 2m
kubectl -n dso202-a3-helm-prod logs task-tracker-prod-test-connection 2>&1 | tail -2

for STACK in "kz-dev" "kz-prod" "helm-dev" "helm-prod"; do
  hr "5. ASSIGNMENT 2 BEHAVIOUR PRESERVED: $STACK"
  check_stack "dso202-a3-$STACK" "tasktracker-$STACK.dso202.local" "status-$STACK.dso202.local"
done

hr "6. KUSTOMIZE: content -> hash -> reference -> Pod template -> rollout"
NS=dso202-a3-kz-dev
APP_CONFIG='{.spec.template.spec.containers[0].env[3].valueFrom.configMapKeyRef.name}'
OLD_POD=$(kubectl -n $NS get pod -l tier=backend -o jsonpath='{.items[0].metadata.name}')
echo "before: $(kubectl -n $NS get deploy backend -o jsonpath="$APP_CONFIG")  pod=$OLD_POD"
cp "$APP_ENV" "$WORK/app.env.orig"
sed -i 's|^CORS_ORIGIN=.*|CORS_ORIGIN=https://example.dso202.local|' "$APP_ENV"
echo "\$ kubectl diff -k overlays/dev   # one word changed in app.env"
kubectl diff -k "$ROOT/kustomize/overlays/dev" | grep -E '^[-+] .*(name: task-tracker-app-config|CORS_ORIGIN: )' | sort -u
kubectl apply -k "$ROOT/kustomize/overlays/dev" | grep -E 'app-config|deployment.apps/(backend|frontend)'
kubectl -n $NS wait --for=delete "pod/$OLD_POD" --timeout=120s
kubectl -n $NS rollout status deploy/backend --timeout=120s | tail -1
echo "after:  $(kubectl -n $NS get deploy backend -o jsonpath="$APP_CONFIG")  pod=$(kubectl -n $NS get pod -l tier=backend -o jsonpath='{.items[0].metadata.name}')"
echo
echo "# the old ConfigMap is left behind: kubectl apply never prunes (a rollback target, and litter)"
kubectl -n $NS get configmap --no-headers | grep app-config
cp "$WORK/app.env.orig" "$APP_ENV"
kubectl apply -k "$ROOT/kustomize/overlays/dev" >/dev/null
kubectl -n $NS rollout status deploy/backend --timeout=120s | tail -1

hr "7. HELM: the release lifecycle"
R=task-tracker-prod; NS=dso202-a3-helm-prod
echo "# a value flag without -f restarts from chart defaults, so upgrades are all-or-nothing"
echo "\$ helm upgrade $R ./task-tracker -n $NS --set frontend.replicaCount=3"
helm upgrade $R "$CHART" -n $NS --set frontend.replicaCount=3 2>&1 | head -1
echo
echo "# revision 2: a real config change from the same env file plus one override"
CHECK_BEFORE=$(kubectl -n $NS get deploy backend -o jsonpath='{.spec.template.metadata.annotations.checksum/config}')
helm upgrade $R "$CHART" -n $NS -f "$ENVS/prod.yaml" --set backend.corsOrigin=https://other.dso202.local:8443 \
  --wait --timeout 3m 2>&1 | grep -E '^(REVISION|STATUS|DESCRIPTION):'
CHECK_AFTER=$(kubectl -n $NS get deploy backend -o jsonpath='{.spec.template.metadata.annotations.checksum/config}')
echo "checksum/config: ${CHECK_BEFORE:0:16}... -> ${CHECK_AFTER:0:16}... (ConfigMap changed, so Pods rolled)"
echo
echo "# rollback appends a revision that copies revision 1"
run helm rollback $R 1 -n $NS --wait --timeout 3m
run helm history $R -n $NS
echo "CORS_ORIGIN now: $(kubectl -n $NS get configmap task-tracker-config -o jsonpath='{.data.CORS_ORIGIN}')"
echo
echo "# the password is not a value, so it is not in the release record either"
echo "\$ helm get values $R -n $NS --all | grep -ci password"
helm get values $R -n $NS --all | grep -ci password
REC=$(kubectl -n $NS get secret -l owner=helm,name=$R -o name | tail -1)
PASSWORD=$(grep '^DB_PASSWORD=' "$ROOT/kustomize/base/secrets/db-credentials.env" | cut -d= -f2)
echo "decoded release record contains the real password: $(kubectl -n $NS get "$REC" -o jsonpath='{.data.release}' | base64 -d | base64 -d | gunzip | grep -c "$PASSWORD") matches"
echo
echo "# drift: a kubectl edit of a field Helm owns surfaces as a conflict at the next upgrade"
kubectl -n $NS scale deploy/frontend --replicas=3
helm upgrade $R "$CHART" -n $NS -f "$ENVS/prod.yaml" 2>&1 | tail -3 | cut -c1-160
echo
echo "\$ helm upgrade ... --force-conflicts"
helm upgrade $R "$CHART" -n $NS -f "$ENVS/prod.yaml" --force-conflicts --wait --timeout 3m 2>&1 | grep -E '^(REVISION|STATUS):'
echo "frontend replicas back to: $(kubectl -n $NS get deploy frontend -o jsonpath='{.spec.replicas}')"
echo
echo "# packaging: one versioned, distributable artifact"
helm package "$CHART" -d "$WORK"
helm show chart "$WORK"/task-tracker-0.1.0.tgz | grep -E '^(name|version|appVersion):'

hr "8. WHAT REMOVAL LEAVES BEHIND"
echo "# helm uninstall removes the release's objects, but not these:"
run helm uninstall task-tracker-dev -n dso202-a3-helm-dev
run kubectl get all,pvc -n dso202-a3-helm-dev
echo "# the Secrets from outside the chart stay too, and the CRD stays for every other release"
kubectl get secrets -n dso202-a3-helm-dev --no-headers | awk '{print $1}'
kubectl get crd dbbackups.dso202.io --no-headers
echo
echo "# deleting one overlay leaves the other environment's cluster-scoped RBAC alone"
kubectl delete -k "$ROOT/kustomize/overlays/dev" 2>&1 | grep -E '^(namespace|clusterrolebinding)'
run kubectl get clusterrolebinding -l app=task-tracker
kubectl get crd dbbackups.dso202.io --no-headers
echo "kz-prod viewer can still read nodes: $(kubectl auth can-i list nodes --as=system:serviceaccount:dso202-a3-kz-prod:viewer)"
kubectl delete namespace dso202-a3-helm-dev >/dev/null

hr "DONE"
} 2>&1 | tee "$EVIDENCE"
