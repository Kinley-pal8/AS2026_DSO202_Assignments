# DSO202: Assignment 3: Packaging the Task Tracker with Kustomize and Helm

The Assignment 2 stack (no application code changed), delivered twice: as a
Kustomize base with overlays, and as a Helm chart with per-environment values
files. See [Assignment3_guide.md](Assignment3_guide.md) for the task list and
rubric this README evidences, and the [top-level README](../README.md) for how
this relates to the other assignments.

| Stack | Tool | Namespace | App host | Status host |
| --- | --- | --- | --- | --- |
| kz-dev | Kustomize | `dso202-a3-kz-dev` | `tasktracker-kz-dev.dso202.local` | `status-kz-dev.dso202.local` |
| kz-prod | Kustomize | `dso202-a3-kz-prod` | `tasktracker-kz-prod.dso202.local` | `status-kz-prod.dso202.local` |
| helm-dev | Helm | `dso202-a3-helm-dev` | `tasktracker-helm-dev.dso202.local` | `status-helm-dev.dso202.local` |
| helm-prod | Helm | `dso202-a3-helm-prod` | `tasktracker-helm-prod.dso202.local` | `status-helm-prod.dso202.local` |

All four run side by side on one cluster, which is why cluster-scoped objects
and Ingress hosts had to be separated per environment (see below).

---

## Repository layout

```
assignment-3/
├── Assignment3_guide.md            # this assignment's brief + rubric
├── README.md
├── kustomize/
│   ├── crds/                       # applied once per cluster, outside every overlay
│   ├── base/
│   │   ├── kustomization.yaml      # resources + generators
│   │   ├── config/                 # app.env (hashed), db.env (fixed name)
│   │   ├── secrets/                # .example committed; real file gitignored
│   │   ├── cluster-rbac/           # ClusterRoles + binding, imported per overlay
│   │   └── database/ backend/ frontend/ operator/ rbac/ ingress/ governance/
│   └── overlays/
│       ├── dev/                    # namespace, hosts, TLS Secret
│       └── prod/                   # + replicas, sizing, storage, CORS, quota
├── helm/
│   ├── task-tracker/               # the chart: crds/, templates/, values, schema
│   └── environments/               # dev.yaml, prod.yaml, used one at a time
├── scripts/
│   ├── setup.sh                    # cluster, images, ingress-nginx, local secrets, CRD
│   ├── validate.sh                 # every check that needs no cluster (CI-style)
│   ├── deploy-kustomize.sh         # render, diff, apply, wait
│   ├── deploy-helm.sh              # Secrets, then helm upgrade --install
│   └── verify.sh                   # full evidence run
└── evidence/
    └── assignment3-transcript.txt
```

---

## How to deploy

```bash
bash scripts/setup.sh                 # creates the kind cluster dso202-a3
bash scripts/validate.sh              # offline checks for every environment

bash scripts/deploy-kustomize.sh prod # or dev
bash scripts/deploy-helm.sh prod      # or dev

bash scripts/verify.sh                # deploys all four and writes the evidence
```

`setup.sh` uses its own cluster, `dso202-a3`, built from `../kind-cluster.yaml`,
because the Ingress needs that file's port mappings and kind cannot add them to
an existing cluster. It claims host ports 8080, 8443 and 30080, so only one
cluster built from that file can run at a time.

To open a stack in a browser, add its hosts to `/etc/hosts` as `127.0.0.1` and
visit `https://<app host>:8443/`. The certificate is self-signed. Without
editing `/etc/hosts`:

```bash
curl -sk --resolve tasktracker-kz-prod.dso202.local:8443:127.0.0.1 \
  https://tasktracker-kz-prod.dso202.local:8443/api/tasks
```

---

## Task 1: Kustomize base and overlays

**What goes where.** The base answers "what is the Task Tracker?": its tiers,
how they connect, and its RBAC. Each overlay answers "where does it run, and how
big?". Comparing the two rendered environments shows prod changes only replicas,
resources, storage, quota, CORS origin and one annotation, on top of the
namespace and hostnames. Adding the readiness probes took one edit in the base,
and both environments inherited them. That single edit is the drift argument:
with Assignment 2's approach it would have been one edit per copied environment.

**Cluster-scoped objects were the hard part.** A `namespace:` transformer cannot
separate a ClusterRole, because it has no namespace. Left alone, both overlays
would own the same objects, and `kubectl delete -k overlays/dev` would remove
prod's permissions too. A top-level `namePrefix` is not the answer either: it
would rename the `db` Service, which the app reaches by that literal name.
Instead each overlay imports `base/cluster-rbac` through its own small
kustomization, so the prefix applies to that directory only. Kustomize rewrites
the `roleRef`s to match, and the outer `namespace:` transformer sets the
ServiceAccount subject's namespace. The evidence shows this working: deleting
the dev overlay removed only dev's ClusterRoleBinding, and prod's `viewer` could
still read Nodes afterwards.

**The CRD stays outside every overlay** (`kustomize/crds/`). Deleting a CRD
deletes every instance of it in every namespace, so no environment's
`delete -k` should be able to reach it.

**Labels leave selectors alone.** `includeSelectors: false` keeps the new
`app.kubernetes.io/environment` label out of Deployment selectors, which are
immutable after creation.

## Task 2: Patches and generators

Each patch uses the style that suits its change:

| Change | Style | Why |
| --- | --- | --- |
| Backend resources (prod) | Strategic merge | A named container: it reads as Kubernetes |
| ResourceQuota (prod) | Strategic merge | A Kubernetes-shaped fragment |
| Ingress hosts | JSON 6902 | Exact positions in the `rules` and `tls` arrays |
| `proxy-body-size` (prod) | JSON 6902, inline | One value; the key needs `~1` for its `/` |
| Database storage (prod) | JSON 6902, inline | `volumeClaimTemplates` has no merge key, so a strategic merge would replace the whole entry |

Replica counts use the purpose-built `replicas:` field instead of a patch, and
`CORS_ORIGIN` uses `behavior: merge` on the base's generator.

**The prod quota is a calculation, not a guess.** Prod's steady-state memory
limit total is 1664Mi. During a rolling update of both Deployments, one surge
Pod each adds 512Mi, reaching 2176Mi. That exceeds the base's 2Gi quota, which
would refuse the surge Pods, so the overlay raises it.

**Not every generated name can have a hash, and this was the key design
decision.** The hash chain is the reason to use a generator:

```
content changes -> hash changes -> reference changes -> Pod template changes -> rollout
```

But Kustomize can only rewrite references in YAML. The DbBackup Operator's
compiled code looks up `task-tracker-config` and `task-tracker-secret` by those
literal names, so a hash on either would make every backup Job fail. Config is
therefore split in two:

| Generator | Name | Holds | Hash |
| --- | --- | --- | --- |
| `config/app.env` | `task-tracker-app-config` | `APP_PORT`, `CORS_ORIGIN`, `BACKEND_URL` | Yes: changes roll out |
| `config/db.env` | `task-tracker-config` | `DB_*`, `POSTGRES_DB` | No: the Operator reads it |
| `secrets/db-credentials.env` | `task-tracker-secret` | credentials | No: the Operator reads it |

The cost is that editing a fixed-name object does not restart Pods, so a
password change needs a manual `kubectl rollout restart`. The cleaner long-term
fix is making those names Operator settings, which was out of scope because it
means changing Assignment 2's code.

The evidence shows the chain live: one edit to `app.env` changed the ConfigMap
name, the Deployment's reference and then the Pod name. The old ConfigMap
remained, because `kubectl apply` never prunes. That leftover is useful for a
rollback but is litter over time.

**Secrets.** `secretGenerator` reads a gitignored file with a password generated
by `setup.sh`, and the certificate is generated the same way. This improves on
Assignment 2, which committed base64 credentials. The trade-off is real: the
notes ask for builds that do not depend on untracked files, and a fresh clone
cannot render an overlay until `setup.sh` has run. Keeping credentials out of
git was judged the more important of the two. A production answer would be an
external secret manager, because a Kubernetes Secret is still only base64.

## Task 3: The Helm chart

The chart follows the conventions in the notes: `_helpers.tpl` with
chart-prefixed names, a small stable selector label set separate from the full
recommended labels, a `required` environment, documented `values.yaml`, and
`toYaml | nindent` for blocks. Annotation values are quoted one at a time,
because an unquoted `"true"` would reach the API server as a boolean.

**Decisions specific to this app:**

* **Fixed object names.** Charts usually name objects `<release>-<chart>`. This
  one keeps `db`, `backend` and `task-tracker-config`, because the Operator and
  the app use those literal names. The rule is therefore one release per
  namespace, and Helm's ownership check refuses a second. Cluster-scoped objects
  do include the namespace, for the same reason as the Kustomize prefix.
* **`checksum/config` replaces the name hash.** Helm keeps one fixed-name
  ConfigMap, and a hash of it in each Pod template provides the same rollout on
  change. This is why the split Kustomize needed is unnecessary here. Evidence:
  revision 2 changed the checksum and rolled the Pods.
* **Secrets stay outside the chart.** Helm stores all values in its release
  record, so a password in values would be readable by anyone able to read
  Secrets in the namespace. `deploy-helm.sh` creates the Secrets first, and the
  chart only references them. Evidence: `helm get values --all` has no match for
  "password", and the decoded release record does not contain the real password.
* **`crds/` for the CRD.** Helm installs CRDs before templates and does not
  upgrade or delete them, so two releases can share it and uninstalling one
  cannot destroy the other's `DbBackup` objects. Evidence: the CRD survived
  uninstall. The cost is that a CRD schema change must be applied by hand.
* **Environment files are complete and used alone.** The evidence shows why:
  layering `prod.yaml` then `dev.yaml` gives a render labelled dev with prod's
  sizing.

**A real bug the tools surfaced.** Assignment 2's aggregated ClusterRole declares
`rules: []`. Under Helm 4's server-side apply, that makes Helm a co-owner of a
field the API server's aggregation controller writes, so the second apply fails:
`conflict with "clusterrole-aggregation-controller": .rules`. This was confirmed
by test. Both deliverables now omit `rules`, and upgrades pass.

**Readiness probes were added to all three tiers.** Assignment 2 had none, so a
wait would have reported success once containers merely started. The backend's
probe uses `/api/status`, so a Pod is only Ready when it can reach the database.

## Task 4: Validation and the release lifecycle

No single check catches everything, and the evidence shows each one's limit:

| Mistake | `helm lint` | `helm template` | Schema | `kubectl --dry-run=server` |
| --- | --- | --- | --- | --- |
| No environment chosen | Warns, exits 0 | Fails | Allowed by design | Not reached |
| Unquoted tag `1.0` (renders `:1`) | Fails | Fails | Catches it | Not reached |
| `latest`, 0 replicas, unknown environment | Fails | Fails | Catches all, at once | Not reached |
| Misspelled field (`replica:`) | Passes | Passes | Cannot see it | Catches it |

That is why `validate.sh` renders every environment instead of only linting, and
why the evidence run adds a server-side check.

**Lifecycle, all shown in the transcript:**

* **`helm test`** runs a Pod that confirms the frontend answers and the backend
  reports `"db":"connected"`. A `deployed` status alone only means the API server
  accepted the objects.
* **Value loss on upgrade.** `helm upgrade --set ...` with no `-f` restarts from
  chart defaults. The notes describe this silently dropping settings. Here the
  `required` environment makes it fail loudly instead.
* **Rollback** appended revision 3 as a copy of revision 1, restoring the ConfigMap
  together with the workloads. `kubectl rollout undo` would not do this. Rollback
  does not restore database contents.
* **Drift.** `kubectl scale` on a Helm-owned field made the next upgrade fail with
  a server-side apply conflict. `--force-conflicts` took ownership back. The failed
  attempt stays in history as a revision, so the next success was revision 5.
* **Uninstall** removed the release's objects but left the PVC (created by the
  StatefulSet controller, not Helm), the two out-of-chart Secrets, the CRD and the
  namespace. The PVC surviving protects data, and it means cleanup is a separate
  decision.

---

## Kustomize compared with Helm, on this app

| Question | Kustomize | Helm |
| --- | --- | --- |
| Source files | Valid Kubernetes YAML | Templates, valid only once rendered |
| Environment differences | Patches on real objects | Values through an explicit interface |
| Config change triggers a rollout | Name hash (not usable where the Operator reads a fixed name) | Checksum annotation (no constraint on names) |
| Bad input | Fails at build or at the API server | Rejected early by `required` and the schema |
| "What is deployed?" | Not recorded in the cluster | `helm list`, `history`, `get values` |
| Rollback | Revert in Git and apply again | `helm rollback`, including ConfigMaps |
| Removed objects | Left behind unless pruned | Removed by the next upgrade |
| Tooling needed | `kubectl` alone | A separate binary |

**The recommendation for this project is Helm as the deliverable.** This app has
a CRD, cross-tier configuration and an Operator, which benefit from a versioned
unit with a validated interface and group rollback. Kustomize was the simpler
tool to read and to review, and it would be the better choice for a team
adjusting its own manifests. The two are not exclusive: a common pattern is to
install a chart and apply organisation-specific patches with Kustomize.

---

## Evidence

Full command transcript: **`evidence/assignment3-transcript.txt`**, produced by
`scripts/verify.sh` from a clean slate against a live single-node kind cluster
(Kubernetes v1.36.1, Helm v4.3.1, Kustomize v5.8.1). The errors in it are the
deliberate failure demonstrations described above.

| Transcript section | Shows |
| --- | --- |
| 1, 2 | Offline checks and what each validation layer catches |
| 3, 4 | Both overlays and both releases deployed; `helm test` |
| 5 | StatefulSet, Ingress, RBAC and Operator proven on each of the four stacks |
| 6 | The hash-to-rollout chain |
| 7 | Upgrade, checksum rollout, rollback, secrets, drift, packaging |
| 8 | What uninstall and `delete -k` leave behind |

---

## Constraints checklist

* [x] App image tags pinned at `:1.0`; `validate.sh` and the schema enforce it.
* [x] No credential or private key committed; both are generated and gitignored,
      and neither appears in the evidence.
* [x] `tier` labels on every Pod template, Deployment, StatefulSet and Service,
      now including the Operator.
* [x] The database is headless and unreachable from outside; no NodePort or
      LoadBalancer Service exists, which `validate.sh` enforces.
* [x] All Assignment 2 behaviour proven on all four stacks.
