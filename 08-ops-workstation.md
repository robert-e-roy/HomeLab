# free — ops workstation and inference host

How to rebuild free (Mac mini, 192.168.12.13). It is not a cluster node. It is the
machine the stack is operated from, and the host that serves the local model the
cluster calls. See 03-architecture.md for its place in the stack and
stack-diagram.png for the picture.

Software snapshot captured 2026-12-20. The full, reproducible source of truth is a
Brewfile (see "Reproduce" at the bottom); the lists here are the curated read.

## Base: Homebrew

Everything below is installed with Homebrew. Install it first:

```
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

## Ops and cluster toolchain (the part that makes free the control point)

Cluster control and IaC:

- kubernetes-cli (kubectl) — talks to the cluster, kubeconfig points at giga .10
- helm — Helm charts
- opentofu — IaC, the spine (primary)
- terraform (hashicorp/tap) — installed alongside, OpenTofu is the one in use
- ansible — node and OS config (the machines)
- kubectl-ai — AI-assisted kubectl
- headlamp (cask) — Kubernetes GUI dashboard
- gitleaks — secret scanning (security pillar)
- siege — HTTP load testing

Containers and local VMs (build and test images before the cluster):

- docker — build images
- container, vfkit — Apple container CLI and its lightweight VM
- multipass (cask) — Ubuntu VMs
- qemu — emulation and VMs

Cloud:

- gcloud-cli (cask) — GCP, for the hybrid cloud layer

## Inference and AI toolchain (the inference-host role)

- Ollama — the menu-bar app (not brew), network-exposed via its setting so it binds
  0.0.0.0:11434. Coming back after a reboot is handled by ollama-storage (see "Config
  and state on free"), not by Ollama's own login item. Serves the local open model that
  the cluster
  reaches through the ollama.ai service (tofu/ollama.tf). The brew ollama formula was
  removed to avoid a port 11434 conflict; the app provides the CLI at
  /usr/local/bin/ollama. In-cluster callers use http://ollama.ai:11434, callers on the
  Mac or the LAN use http://192.168.12.13:11434.
- Ollama model storage lives on the external volume at
  /Volumes/AIStorage/ollama/models. That volume is a disk image,
  /Volumes/Extreme/AIStorage.sparsebundle, on the external Extreme drive; macOS mounts
  the drive by itself but not the image. It is reached through the ~/.ollama symlink
  (~/.ollama -> /Volumes/AIStorage/ollama). The app Settings -> Model location
  MUST point at the models subdir, not its parent. If it points at ~/.ollama
  (or /Volumes/AIStorage/ollama), the server looks for manifests/ and blobs/ one
  level too high, logs total blobs: 0, and ollama ls shows nothing even though the
  data is intact. Fix: set Model location to /Volumes/AIStorage/ollama/models in
  the app (durable across reboot; launchctl setenv OLLAMA_MODELS is wiped on
  reboot). After any model-path change, fully quit and relaunch the app so the
  running server picks up the new path.
- olleh (mattt/tap) — Ollama helper
- hf — Hugging Face CLI (pull models)
- aider — AI pair-programming CLI
- gemini-cli — Google Gemini CLI
- miniconda (cask) — Python environment for ML work
- mysql-connector-python (cask)

## Data and databases

- mysql-client@8.4 — MySQL / MariaDB client
- dbeaver-community (cask) — database GUI

## Also installed (general dev, media, utilities — not part of the stack)

Kept for other work; listed so a rebuild knows what was there, but none is needed to
run the lab.

- Languages and compilers: go, rust, ghc, julia, sbcl, clisp, gnu-apl, gnucobol,
  fpc, openjdk, php, pypy3.11, python@3.11, python-tk@3.14
- iOS and mobile dev: fastlane, xcodegen, react-native-cli, axe (cameroncooke/axe)
- Build and libs: cmake, automake, spdlog, utf8cpp, mbedtls@3, icu4c@78,
  openssl@1.1, openssl@3.0, jpeg, qt
- Media: ffmpeg-full, imagemagick, exiftool, media-info, mpv, opencv, librsvg,
  transmission-cli
- CLI utilities: fzf, fd, ripgrep, fclones, fdupes, f2, neovim, vim, gh, git,
  git-filter-repo, tldr, ddgr, newsraft, ical-buddy, zzz, httpd
- Network and perf: iperf, iperf3, speedtest-cli, speedtest (ookla)
- Other casks: chromium, wifi-explorer, xquartz

## Versions (2026-12-20)

```
kubectl (client)  v1.36.1
opentofu          v1.13.12
ansible core      2.22.1
ollama            0.40.21
git               2.54.0 (Apple Git-157)
python3           3.14.11
```

Note: the kubectl client is v1.36 while the cluster is v1.37. Within the one-minor
skew window, so fine; bump when convenient.

## Config and state on free

- Kubeconfig at ~/.kube/config, pointed at giga (192.168.12.10). This is what
  kubectl, OpenTofu and Helm all authenticate through.
- node-watch: the cluster node-down alerter runs here under launchd
  (scripts/node-watch.sh, scripts/k8-notify.sh, com.robroy.k8nodewatch.plist).
- ollama-storage: at login, mounts the AIStorage image and then starts Ollama, in that
  order, and notifies if either fails (scripts/ollama-storage.sh,
  com.robroy.ollamastorage.plist, copied to ~/Library/LaunchAgents). It also remounts
  the image if it is ever unmounted. Quitting Ollama by hand sticks until the next
  reboot. Log: /tmp/ollamastorage.out and .err. Install:
  `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.robroy.ollamastorage.plist`
- Lab vault: keychain-backed secrets and host references (notify_mac_host,
  OLLAMA_API_BASE, and so on).
- Python: the mypthonenv virtualenv for the Python tooling and agents.

## Reproduce

Generate a Brewfile so the whole set is one-command reinstallable, and commit it:

```
brew bundle dump --file=~/Projects/HomeLab/Brewfile --force
```

On a fresh machine, after installing Homebrew:

```
brew bundle install --file=~/Projects/HomeLab/Brewfile
```

The Brewfile is the source of truth for exact packages; this doc is the curated,
explained view.
