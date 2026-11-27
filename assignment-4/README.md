# DSO202: Assignment 4: GitOps Delivery of the Task Tracker with Argo CD

> **This assignment lives in its own repository:**
> **https://github.com/Kinley-pal8/dso202-gitops**

The brief requires a dedicated public repository named `dso202-gitops`. Argo CD
reads its desired state from that repository, and the Git history itself
(pull requests, tags, the revert) is part of the evidence. This folder only
points to it. Nothing here is deployed. See the [top-level README](../README.md)
for how this relates to the other assignments.

## Submission

| Item | Value |
| --- | --- |
| Repository | https://github.com/Kinley-pal8/dso202-gitops |
| Commit SHA of `main` at submission | [`a59526ddda19ba7ec1638fd08fe6d8f90b76fa7b`](https://github.com/Kinley-pal8/dso202-gitops/commit/a59526ddda19ba7ec1638fd08fe6d8f90b76fa7b) |
| Release tags | [`v1.0.0`](https://github.com/Kinley-pal8/dso202-gitops/tree/v1.0.0), [`v1.1.0`](https://github.com/Kinley-pal8/dso202-gitops/tree/v1.1.0), [`v1.2.0`](https://github.com/Kinley-pal8/dso202-gitops/tree/v1.2.0), plus [`v1.2.1`](https://github.com/Kinley-pal8/dso202-gitops/tree/v1.2.1) (a fix made after Task 9) |
| Pull requests (Task 7 and the fix) | [#1 to #7, all merged](https://github.com/Kinley-pal8/dso202-gitops/pulls?q=is%3Apr+is%3Aclosed) |

## Where to find each deliverable

| What | Link |
| --- | --- |
| README: purpose, pinned versions, build-from-empty commands, cleanup, credential handling, deviations, answers Q1 to Q6 | [README.md](https://github.com/Kinley-pal8/dso202-gitops/blob/main/README.md) |
| Evidence: command output for Tasks 1 to 9, plus "Corrections after Task 9" | [docs/evidence.md](https://github.com/Kinley-pal8/dso202-gitops/blob/main/docs/evidence.md) |
| Screenshots | [docs/screenshots/](https://github.com/Kinley-pal8/dso202-gitops/tree/main/docs/screenshots) |
| The Helm chart (the Assignment 3 chart, reduced to the workload layer) | [charts/tasktracker/](https://github.com/Kinley-pal8/dso202-gitops/tree/main/charts/tasktracker) |
| Argo CD install, root Application, projects, Applications | [bootstrap/](https://github.com/Kinley-pal8/dso202-gitops/tree/main/bootstrap), [argocd/](https://github.com/Kinley-pal8/dso202-gitops/tree/main/argocd) |
| Per-environment platform layer (namespace, quota, RBAC, SealedSecret) | [platform/](https://github.com/Kinley-pal8/dso202-gitops/tree/main/platform) |
| Source of the stand-in `1.1` release images (tutor-approved) | [stand-in-images/](https://github.com/Kinley-pal8/dso202-gitops/tree/main/stand-in-images) |

## Summary

| Task | Outcome |
| --- | --- |
| 1. Repository and chart | Chart contract C1 to C11 met: images as values, no Secret rendered, readiness probes, sync waves, 120 s progress deadline. |
| 2. Argo CD | v3.5.6, installed with Kustomize from a pinned upstream manifest. All 7 Pods running. |
| 3. Projects and root | `platform` project and app-of-apps `root` applied by hand. Everything else is created by `root` from Git. Least-privilege `dso202` project. |
| 4. Credentials | Sealed Secrets 0.40.0 installed from Git. Credentials committed only as SealedSecrets (strict scope, sealed per environment). Sealing key backed up outside Git. |
| 5. Workloads | dev follows `main` (automated, prune, self-heal) on `http://localhost:30080`. Staging follows a Git tag and is synced by hand. Waves database, backend, frontend, then a PostSync smoke test. |
| 6. Argo CD RBAC | A read-only `reviewer` account, with log access granted through a commit. |
| 7. Releases | Frontend 1.1 promoted through tag `v1.1.0`. Faulty backend 1.1 observed, diagnosed from its logs, refused by `argocd app rollback`, recovered with `git revert`, then fixed forward with a value and promoted as `v1.2.0`. Staging never ran the faulty release. |
| 8. Drift drills | Self-heal in dev, drift only reported in staging, pruning of a removed file, and the project rejecting a ResourceQuota. Each drill has a written prediction. |
| 9. Rebuild | Cluster deleted and rebuilt from the repository plus the backed-up sealing key: 7 min 11 s to a working dev frontend, with both environments verified. |

The tutor-issued `1.1` image tags were never published. As instructed by the
tutor, stand-in `1.1` images were built from the provided source and are
documented in the repository.

## Run it

```bash
git clone https://github.com/Kinley-pal8/dso202-gitops.git
cd dso202-gitops
# then follow "Build the whole environment from an empty machine" in its README
```

It uses its own kind cluster, `dso202-gitops`, which maps host port 30080 as
the `dso202` cluster above does. Delete the other cluster first (`kind delete
cluster --name dso202`).
