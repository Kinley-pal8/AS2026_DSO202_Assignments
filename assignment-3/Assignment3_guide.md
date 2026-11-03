# DSO202: Assignment 3: Packaging the Task Tracker with Kustomize and Helm

**Module:** DSO202: Scaling, Orchestration, Monitoring & Observability
**Scope:** package and configuration management (Kustomize and Helm)
**Weighting:** 10 marks (of the module's four assignments, each 10 marks)

---

## 1. Overview

The brief for this assignment was one instruction: *"Utilize the concepts and
knowledge gained from the Unit 4 lectures to effectively implement Assignment 2
using package and configuration management tools."* This document turns that
instruction into a concrete task list, in the same style as the guides for
Assignments 1 and 2. The tasks and the rubric below are this submission's own
interpretation, not an issued marking scheme.

The references supplied with the brief were `01-kustomize-concepts.md`,
`02-patches-and-generators.md` and `Unit III 3.2 — Helm` (which numbers Kustomize
as Unit III 3.1). The supplied Helm PDF ends at section 3.2.3.2, so sections
3.2.4 to 3.2.8 (hooks, dependencies, CRD handling, distribution, industry
practice) were not available beyond the summary in its introduction.

The Assignment 2 stack (StatefulSet database, Ingress, RBAC, DbBackup Operator)
is delivered twice with no application code changes: as a Kustomize base with
overlays, and as a Helm chart with per-environment values files. Each tool
deploys a `dev` and a `prod` environment, side by side on one cluster.

---

## 2. Learning Outcomes Addressed

| Topic | Where addressed |
| --- | --- |
| Kustomize: base and overlays | Task 1: `kustomize/base/`, `kustomize/overlays/` |
| Kustomize: patches and generators | Task 2: both patch styles, `configMapGenerator`, `secretGenerator` |
| Helm: charts, templates, values | Task 3: `helm/task-tracker/`, `helm/environments/` |
| Helm: validation and the release lifecycle | Task 4: `values.schema.json`, `helm test`, upgrade, rollback, uninstall |

---

## 3. Tasks

### Task 1: Kustomize base and overlays

- A deployable `base/` holding what every environment shares, with no namespace,
  hostname or sizing decision in it.
- `dev` and `prod` overlays holding only what differs, with no copied resource YAML.
- A render, diff, apply, verify, delete workflow using `kubectl -k`.
- Labels added without touching selectors.

### Task 2: Patches and generators

- At least one strategic-merge patch and one JSON 6902 patch, each used where it
  fits, including a `~1`-escaped annotation key.
- `configMapGenerator` and `secretGenerator`, with the content-to-rollout chain
  demonstrated live.
- A justified decision on where, if anywhere, the name hash is disabled.

### Task 3: A Helm chart

- A `v2` chart with `Chart.yaml`, documented `values.yaml`, `_helpers.tpl`, the
  recommended labels, `NOTES.txt` and a checksum annotation.
- Environment files kept outside the chart and applied alone, never layered.
- The CRD handled through `crds/`.
- No credential or private key passed through values.

### Task 4: Validation and the release lifecycle

- A `values.schema.json` that rejects the unquoted-tag mistake and the `latest` tag.
- Validation for every environment, plus a server-side check, showing what each
  layer does and does not catch.
- `helm test`, an upgrade, a rollback, a drift conflict and an uninstall, each
  shown live, including what uninstall leaves behind.

---

## 4. Non-Negotiable Constraints (carried over from Assignment 2)

- No image tag other than `:1.0` for the three app tiers; no `latest`.
- No credential in plaintext in any committed file. Generated secrets are never committed.
- Every Pod template, Deployment, StatefulSet and Service carries a `tier` label.
- The database is never exposed; only the Ingress reaches the frontend and backend.
- Every Assignment 2 behaviour still works, under both tools, in both environments.

---

## 5. Marking Rubric

| Criterion | Marks | Evidence expected |
| --- | --- | --- |
| Kustomize structure | 2 | Base and overlays deploy; overlays are thin; selectors untouched |
| Patches and generators | 2 | Both patch styles justified; hash-to-rollout chain shown live |
| Helm chart quality | 2 | Lints and renders per environment; conventions followed; no secret in values |
| Validation and lifecycle | 2 | Schema failures, `helm test`, upgrade, rollback, drift and uninstall shown live |
| Assignment 2 preserved | 1 | StatefulSet, Ingress, RBAC and Operator proven on all four stacks |
| Documentation | 1 | README explains the *why* and compares the tools on this app |
| **Total** | **10** | |

---

## 6. Submission Checklist

- [x] Kustomize base with dev and prod overlays, and no copied resources
- [x] Strategic-merge and JSON 6902 patches both used
- [x] ConfigMap and Secret generators used; hash-to-rollout chain demonstrated
- [x] Helm chart with schema, helpers, test, CRD and environment files
- [x] Install, test, upgrade, rollback, drift and uninstall demonstrated
- [x] Assignment 2 behaviour proven on all four stacks
- [x] README documents the reasoning for each task, not only the steps
- [x] All files committed to version control
