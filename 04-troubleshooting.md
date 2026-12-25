# Troubleshooting Playbook

Deliberate failure drills on the cluster, plus the real symptoms, causes and fixes.
Each entry is something broken on purpose to learn the diagnosis path: read
`kubectl describe pod` and `kubectl get events --sort-by=.lastTimestamp` before
reaching for logs.

Baseline workload: a `traefik/whoami` Deployment plus a Service.

Reset between drills:

```
kubectl rollout undo deployment/whoami
```

Watch while each one happens:

```
kubectl get pods -w -l app=whoami
```

## Drills

1. Bad image tag — documented below.
2. Missing ConfigMap (envFrom) — documented below.
3. Readiness probe that never passes (closed port) — documented below.
4. Memory limit too low (OOMKilled) — documented below.
5. amd64-only image forced onto an arm64 Pi — documented below.

---

### 1. Bad image tag

Break:

```
kubectl set image deployment/whoami whoami=traefik/whoami:doesnotexist
```

Symptom: the new pods stay in ImagePullBackOff, Ready False.

Diagnosis, no logs needed because the container never started:

```
kubectl get events --sort-by=.lastTimestamp
kubectl describe pod <new-pod>
```

Events show Pulling, then Failed to pull with code = NotFound and "not found". The
pod State is Waiting, Reason ImagePullBackOff.

Cause: the image tag does not exist in the registry.

Fix:

```
kubectl rollout undo deployment/whoami
```

Key behavior: the old pods keep serving the whole time. A rolling update will not
retire an old pod until a new one reports Ready, and these never do, so the rollout
is wedged but live traffic is untouched. Lesson: a bad image is a non-event if your
readiness gating is correct, and a silent outage if it is not.

### 2. Missing ConfigMap (envFrom)

Setup, the realistic version where config vanishes under a working deployment:

```
kubectl create configmap missing-config --from-literal=GREETING=hello
kubectl set env deployment/whoami --from=configmap/missing-config
kubectl delete configmap missing-config
kubectl rollout restart deployment/whoami
```

Symptom: new pods stay Waiting with Reason CreateContainerConfigError.

Diagnosis:

```
kubectl describe pod <new-pod>
kubectl get events --sort-by=.lastTimestamp
```

State is Waiting, Reason CreateContainerConfigError. The pull succeeded, so the break
is one stage later: the kubelet cannot build the container environment because the
referenced ConfigMap is gone.

Cause: the pod template references a ConfigMap via envFrom that no longer exists.

Fix: restore the ConfigMap (or remove the reference from the template):

```
kubectl create configmap missing-config --from-literal=GREETING=hello
```

Contrast with drill 1: ImagePullBackOff fails at the pull; CreateContainerConfigError
fails after a successful pull, while assembling config. The status word tells you
which stage broke, which tells you where to look.

Key behavior: the already-running pods kept serving the whole time, because their
environment was resolved when they started. The failure only appeared on the restart
that created new pods. That is why this surfaces hours or days after the ConfigMap
was deleted, not at the moment of the change, the 3am failure rather than the deploy
failure.

### 3. Readiness probe that never passes (closed port)

Note on the target: traefik/whoami answers 200 on any path, so a probe aimed at a
bogus path would still pass. To fail deterministically, aim it at a closed port.

Break, patch a readiness probe onto the container (heredoc keeps the quoting clean):

```
cat > /tmp/probe.yaml <<EOF
spec:
  template:
    spec:
      containers:
        - name: whoami
          readinessProbe:
            httpGet:
              path: /health
              port: 9999
            periodSeconds: 5
            failureThreshold: 3
EOF
kubectl patch deployment whoami --patch-file /tmp/probe.yaml
```

Symptom: the new pod goes Running but stays 0/1, Ready never flips to True.

Diagnosis:

```
kubectl describe pod <new-pod>
kubectl get endpoints whoami
```

describe shows State Running with Ready False and ContainersReady False, while
Initialized and PodScheduled are True, the pod came all the way up and then failed the
gate. The Readiness line reports an http-get on port 9999, and Events repeat Unhealthy
with "readiness probe failed: dial tcp ...:9999: connect: connection refused". Restart
Count stays 0, readiness does not restart the container, it only gates it. Logs are
quiet because nothing in the process broke.

The endpoints command is the payoff: the Service lists only the old ready pods, and
the new not-ready pod IP is absent. A not-ready pod is removed from the Service
endpoints and receives no traffic, even though its process is running. v1 Endpoints is
deprecated in v1.33+, same view from:

```
kubectl get endpointslices -l kubernetes.io/service-name=whoami
```

Cause: the probe targets a port nothing listens on, so it never returns 2xx. The
kubelet holds the pod not Ready and the endpoints controller keeps it out of the
Service.

Fix:

```
kubectl rollout undo deployment/whoami
```

(or patch the probe back to port 80, path /health.)

Key behavior: Running is not Ready. The container was alive the whole time, State
Running, zero restarts, but Ready False meant zero traffic. From kubectl get pods it
looks healthy, from a user it is gone. Readiness is the gate between process-alive and
in-rotation.

Contrast with liveness: a failing readiness probe pulls the pod out of the Service but
leaves it running; a failing liveness probe restarts the container. Readiness gates
traffic, liveness recovers a hung process, do not swap them. And as in drill 1, the
rolling update stays wedged but live, the surge pod never goes Ready, so the old ready
pods are never retired and keep serving.

### 4. Memory limit too low (OOMKilled)

Break, cap memory below the container working set:

```
kubectl set resources deployment/whoami --limits=memory=4Mi
```

Symptom: each new pod runs fine for a couple of minutes, then STATUS flips to
OOMKilled and restarts, with RESTARTS climbing. Left alone it settles into
CrashLoopBackOff as the restart backoff grows (10s, 20s, 40s, up to a 5m cap).

Diagnosis:

```
kubectl describe pod <pod>
```

In the container block:

- Last State Terminated, Reason OOMKilled, Exit Code 137. 137 is 128 plus 9, SIGKILL
  from the kernel OOM killer. (143 would be 128 plus 15, a graceful SIGTERM, a
  different story entirely.)
- State may read Running with Ready True if you catch it mid-cycle. Here it ran about
  2m45s (Started 16:14:23, Finished 16:17:08) before the first kill. The limit sat
  just under steady-state working set, so the OOM is delayed, not at startup. A slow
  creep across the limit looks intermittent and flaky in the wild, not like an obvious
  startup crash.
- Limits memory 4Mi and Requests memory 4Mi are both set even though only the limit
  was given, Kubernetes copies a lone limit into the request.
- QoS Class Burstable, up from BestEffort in drill 3. Setting a limit changed the
  pod eviction priority: under node memory pressure BestEffort pods are evicted first,
  then Burstable, Guaranteed last. Limits are not just ceilings, they set survival
  order.

Do not be misled by a readiness probe EOF event that appears around the kill. The
server dies mid-request, so the probe connection drops and reports EOF, that is
downstream of the OOM, not a separate fault.

Cause: the container working set exceeds the cgroup memory limit, so the kernel
OOM-kills it. Kubernetes sees exit 137 and restarts per restartPolicy, repeatedly,
which surfaces as CrashLoopBackOff.

Fix:

```
kubectl rollout undo deployment/whoami
```

or raise or remove the limit:

```
kubectl set resources deployment/whoami --limits=memory=128Mi
```

Key behavior:

- OOMKill is the kernel, not Kubernetes. The cgroup limit is enforced by the Linux
  OOM killer, Kubernetes only reads the 137 and restarts. Always read Last State,
  Reason for the why, CrashLoopBackOff on its own is a symptom that says the pod keeps
  dying, never why.
- The dangerous twist versus drills 1 and 3: the new pods passed readiness before they
  began OOMing, so the rolling update completed and retired the known-good old pods.
  The gate let a bad version all the way through and the whole Service degraded, worse
  than a wedged rollout that at least leaves good pods serving. What prevents it is a
  probe tuned to real health plus a memory limit set from observed usage, not a guess.

### 5. amd64-only image forced onto an arm64 Pi

The drill unique to a mixed-arch cluster, two amd64 nodes would never show it.

Break, swap to a single-platform amd64 image and pin the pod to an arm64 node so a Pi
is handed a binary built for a different CPU:

```
cat > /tmp/arm.yaml <<EOF
spec:
  template:
    spec:
      nodeSelector:
        kubernetes.io/arch: arm64
      containers:
        - name: whoami
          image: amd64/nginx:alpine
EOF
kubectl patch deployment whoami --patch-file /tmp/arm.yaml
```

Symptom: the new pod schedules onto a Pi (Node pirate, chosen by the arm64 selector),
then stays Pending with the container Waiting, Reason ErrImagePull, then
ImagePullBackOff.

Diagnosis:

```
kubectl describe pod <new-pod>
kubectl logs <new-pod>
```

The Failed event is the whole story: "Failed to pull image amd64/nginx:alpine ...
code = NotFound desc = no match for platform in manifest: not found". The image exists
in the registry, but it has no linux/arm64 entry, so containerd on the Pi refuses it
before unpacking. logs are useless here, the container never started, so kubectl logs
returns only "waiting to start: trying and failing to pull image". This is exactly why
the playbook rule is describe and events first, logs last.

Cause: a container image with no build for the node CPU architecture. The pod landed
on an arm64 node (forced by nodeSelector) and the image offers only linux/amd64.

Pull-time versus run-time: this image is a manifest index that advertises only
linux/amd64, so the mismatch is caught at the pull stage, clean and early. A bare
single-arch image with no index would instead pull on any node and then die at exec
with "exec format error", a CrashLoopBackOff whose cause is in the logs. Modern
official images are indexes, so the usual symptom in a mixed cluster is this pull-time
platform rejection, the better of the two.

Contrast with drill 1: both end in ImagePullBackOff, but for opposite reasons. Drill 1
the tag did not exist, the image was absent. Here the image is present but has no
variant for this node. Same status word, different Failed message, read the message,
not just the status.

Fix:

```
kubectl rollout undo deployment/whoami
```

back to the multi-arch traefik/whoami, which carries an arm64 build. If you must run an
image that ships only one arch, pin it to matching nodes instead:

```
cat > /tmp/amd.yaml <<EOF
spec:
  template:
    spec:
      nodeSelector:
        kubernetes.io/arch: amd64
EOF
kubectl patch deployment whoami --patch-file /tmp/amd.yaml
```

or build and push a multi-arch image.

Key behavior: in a mixed-arch cluster an arch mismatch is latent. Without the
nodeSelector the scheduler might have placed amd64/nginx on giga (amd64), where it
runs fine, and the failure would surface only the day it landed on a Pi. The durable
fix is multi-arch images for anything that can schedule anywhere, and nodeSelector or
affinity to pin anything single-arch to the CPU it supports. This is a first-class
concern here precisely because the cluster spans amd64 and arm64.

## Node-down alerting (node-watch.sh)

A watcher that notifies once when a node goes NotReady and once when it recovers.
Lives in scripts/node-watch.sh, with scripts/k8-notify.sh as the notifier. Final
design: it runs on the Mac, kubectl points at giga, and it posts a macOS notification
locally. Because the Mac reaches in to giga, it also catches giga itself going down,
kubectl fails and the script alerts "cluster unreachable".

Getting there took four bugs, each worth remembering:

1. mail: command not found. giga has no MTA, so the original mail-based delivery died
   at the send. Fix: stop fighting an MTA on a headless box and deliver through a
   notifier on the Mac instead.

2. Blind monitor reported healthy. The script forced KUBECONFIG to the k3s file at
   /etc/rancher/k3s/k3s.yaml, which is root-only (mode 600). Run as a normal user,
   kubectl could not read it and errored, and 2>/dev/null swallowed the error, so the
   node list came back empty and the script concluded nothing was NotReady, every
   run. The worst failure a monitor can have: it cannot see what it watches, so it
   says all-clear. Fix: use a kubeconfig the running user can read, and treat an
   unreachable cluster as an alert, not as health.

3. SSH flattened the arguments. Running ssh free notify "subject" "body" let ssh join
   everything into one string, which the remote shell re-split on spaces, so the
   notifier saw the text chopped into many args and showed only the first word or
   two. Fix if you must SSH: printf %q each argument so it survives the remote
   re-parse. Better fix: do not SSH at all, run the watcher on the Mac (final design).

4. The notifier crammed both args into one body. osascript display notification was
   given both arguments joined as one string, which macOS truncates. Fix: pass title,
   subtitle and body to display notification separately.

State logic: the script stores the set of NotReady nodes and notifies only when that
set changes, so you get one alert when a node drops and one when it recovers, never a
stream. To force a re-alert while testing, remove the state file:
rm ~/.k3s-node-alert.state.

Schedule it on the Mac with launchd rather than cron, launchd runs in the GUI session,
which GUI notifications need.

## Grafana admin password (distroless image, must live on a PVC)

After moving kube-prometheus-stack onto NAS-backed storage, the Grafana admin login
stopped working. Two things combined, both worth remembering.

1. The password never persisted until Grafana had a PVC. With Grafana on an ephemeral
   emptyDir, every pod restart re-seeded the admin user from the chart secret
   kube-prometheus-stack-grafana, so any password set through the UI was wiped on the
   next restart. The storage migration bounced the pod and reset it yet again. Only
   once Grafana writes to a persistent volume (nfs-client) does a changed password
   survive restarts and node rebuilds. Rule of thumb: if the Grafana password keeps
   "forgetting" itself, the database is ephemeral.

2. Resetting it from the CLI on a distroless image. The Grafana container has no shell
   (sh: executable file not found in $PATH) and grafana-cli is not on PATH. The CLI is
   now a subcommand of the main binary, so call it directly by full path, no shell:

   kubectl -n monitoring exec -it deploy/kube-prometheus-stack-grafana -c grafana -- \
     /usr/share/grafana/bin/grafana cli --homepath=/usr/share/grafana \
     admin reset-admin-password "NEWPASS"

   It prints Admin password changed successfully. Log in as admin with NEWPASS. Because
   the database is on the PVC now, this one sticks.

To read the chart-generated password instead of resetting (exact bytes, often contains
non-printable characters, so pipe straight to the clipboard rather than retyping):

   kubectl -n monitoring get secret kube-prometheus-stack-grafana \
     -o jsonpath="{.data.admin-password}" | base64 -D | pbcopy

## Ollama down after a reboot of free (2026-12-25)

Symptom: port 11434 refused connections after a reboot, and ask-agent had no model
behind it. Nothing alerted: alert-summarizer still showed Completed, because it exits
before calling the model when no alerts are firing.

Cause: the models live in AIStorage.sparsebundle on the external Extreme drive, and the
image was not mounted. Ollama's login item ran against a dangling ~/.ollama symlink and
did not stay up. A LaunchDaemon meant to mount it (com.local.mount-aistorage) ran but
logged "Operation not permitted": under launchd, macOS 27 refuses `diskutil image attach`
access to an image on an external drive, though the same command works in a terminal.

Fix: scripts/ollama-storage.sh, a login agent that mounts the image with `hdiutil attach`
(deprecated, but allowed under launchd) and then starts Ollama. A login agent is enough
because FileVault is on: nothing gets past boot until the password is typed, and that
also logs in. Lesson: test launchd jobs under launchd, not from a terminal; privacy
permissions differ.
