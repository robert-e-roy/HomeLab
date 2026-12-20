# kubectl Cheat Sheet

Quick reference for the home-lab cluster (server giga, agents piusb and pirate).
Grouped by how often you actually reach for each. The five that carry the day:
get, describe, logs, apply, rollout.

## Diagnosis order (form the habit)

describe and its Events first, then logs. The status word tells you the stage, the
event message tells you the cause, and logs only help once the container has started.

```
kubectl describe pod <pod>
kubectl get events --sort-by=.lastTimestamp
kubectl logs <pod>
```

## Tier 1 — daily drivers

```
kubectl get pods
kubectl get pods -o wide
kubectl get svc
kubectl get nodes -o wide
kubectl get deploy
kubectl describe pod <pod>
kubectl logs <pod>
kubectl logs -f <pod>
kubectl logs --previous <pod>
kubectl apply -f <file>.yaml
kubectl apply -f <dir>/
kubectl delete -f <file>.yaml
kubectl delete pod <pod>
```

- get: state at a glance. Add -o wide for node and arch, -w to watch live.
- describe: full detail plus the Events block, first move when something is wrong.
- logs: container output. -f follows, --previous reads the last crashed instance.
- apply: declarative create or update, the one that matters for IaC.
- delete: remove by name or by the same file you applied.

## Tier 2 — frequent

```
kubectl exec -it <pod> -- sh
kubectl run tmp --image=busybox -it --rm -- sh
kubectl run <name> --image=<image>
kubectl rollout status deployment/<name>
kubectl rollout undo deployment/<name>
kubectl rollout restart deployment/<name>
kubectl rollout history deployment/<name>
kubectl port-forward deployment/<name> 8080:80
kubectl port-forward svc/<name> 8080:80
kubectl scale deployment/<name> --replicas=3
kubectl edit deployment/<name>
kubectl set image deployment/<name> <container>=<image>:<tag>
kubectl set resources deployment/<name> --limits=memory=128Mi
kubectl set env deployment/<name> KEY=value
```

- exec: shell into a container to poke around.
- run: create a one-off pod fast, the quickest way to a throwaway container for a
  test or to curl a Service from inside the cluster. Add -it --rm for an interactive
  pod that deletes itself on exit.
- rollout: manage deploys. undo reverts one revision, restart recreates pods,
  history lists revisions.
- port-forward: reach a pod or service from the Mac without exposing it on the LAN.
- scale: change replica count.
- edit: live-edit an object in your editor. Quick, but not reproducible, prefer apply.
- set: imperative field changes for image, env, resources.

## Tier 3 — occasional, ops and learning

```
kubectl top nodes
kubectl top pods
kubectl get events --sort-by=.lastTimestamp
kubectl patch deployment <name> --type=json --patch-file <file>.json
kubectl patch deployment <name> --patch-file <file>.yaml
kubectl cordon <node>
kubectl drain <node> --ignore-daemonsets --delete-emptydir-data
kubectl uncordon <node>
kubectl explain pod.spec.containers
kubectl api-resources
kubectl cluster-info
kubectl config get-contexts
kubectl config use-context <name>
kubectl cp <pod>:/path/file ./file
```

- top: live CPU and memory, needs metrics-server (installed here).
- patch: surgical field edits, json patch for add and remove, merge patch for set.
- cordon, drain, uncordon: take a node out for maintenance. Run drain before
  rebooting a Pi so its pods move off first, then uncordon to let it schedule again.
- explain: built-in schema docs for any resource field, no browser needed.
- api-resources: every resource type with its short name and api group.
- config: switch between clusters and contexts.
- cp: debug and one-off seeding only, not for serving content (ephemeral, one pod).

## Output and filter flags (the force multipliers)

```
kubectl get pods -n <namespace>
kubectl get pods -A
kubectl get pods -o wide
kubectl get deploy <name> -o yaml
kubectl get pods -l app=whoami
kubectl get pods -w
kubectl get pods --field-selector status.phase=Running
kubectl create deployment demo --image=nginx --dry-run=client -o yaml
```

- -n namespace, -A all namespaces.
- -o wide adds columns (node, arch, IP), -o yaml is the full object and the source
  of truth.
- -l filters by label, -w watches live.
- --dry-run=client -o yaml generates a manifest without applying it, the bridge from
  imperative to declarative.

## Resource short names (save typing)

```
po     pods
svc    services
deploy deployments
rs     replicasets
ns     namespaces
cm     configmaps
pv     persistentvolumes
pvc    persistentvolumeclaims
ep     endpoints
no     nodes
```

Example: kubectl get po -o wide is the same as kubectl get pods -o wide.

## This cluster, handy one-liners

```
kubectl get nodes -o wide
kubectl get pods -A -o wide
kubectl get endpointslices -l kubernetes.io/service-name=<svc>
kubectl rollout restart deployment/<name>
```
