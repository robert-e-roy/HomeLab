# Networking (load balancing with MetalLB)

How services get a stable address on the LAN. MetalLB runs in layer-2 mode and hands
out real IPs from a pool, so a Service of type LoadBalancer gets one VIP that balances
across its pods, replacing per-node NodePorts and k3s built-in ServiceLB.

## IP pool and assignments

- MetalLB L2 mode, namespace metallb-system.
- Pool 192.168.12.90-192.168.12.99 (verified free, and the router DHCP range starts at
  .100 so it never leases into the pool).
- Current assignments: traefik 192.168.12.90, apache 192.168.12.91. Each LoadBalancer
  service consumes one pool address.

## Prerequisite: disable k3s ServiceLB

k3s ships ServiceLB (Klipper), which fights MetalLB over LoadBalancer services. Disable
it in /etc/rancher/k3s/config.yaml (a node-level change, so Ansible territory):

   disable:
     - servicelb

Then sudo systemctl restart k3s. Two things that bit us:

- That config file also holds tls-san. Never blind-overwrite it; edit in place or you
  lose the SAN list (and note a stale .202 entry from giga old IP is still in there to
  trim later).
- Disabling ServiceLB stops the controller but does NOT delete the svclb DaemonSet it
  already created. The orphaned pods linger until removed by hand:

   kubectl -n kube-system get ds | grep svclb
   kubectl -n kube-system delete ds svclb-traefik-<hash>

## Install (tofu/metallb.tf)

- helm_release metallb, chart 0.14.9, namespace metallb-system.
- IPAddressPool lan-pool (.90-.99) and L2Advertisement lan-l2 as kubernetes_manifest
  resources, added after the chart so MetalLB CRDs exist at plan time.
- The speaker is a DaemonSet (one per node, answers ARP for the VIPs); the controller is
  a Deployment (allocates IPs). In L2 mode one node is elected leader per VIP and all
  traffic for that VIP enters through it, then kube-proxy balances across the pods.

## Using it

Set a Service to type LoadBalancer and MetalLB assigns the next free pool IP. apache was
flipped from NodePort to LoadBalancer in apache.tf and picked up .91.

## Gotchas

- Do NOT ping a MetalLB L2 VIP to test it. The IP is not bound to any interface; the
  speaker only answers ARP and kube-proxy forwards the service ports (80/443). ICMP has
  no listener, so ping times out even when the service is perfectly healthy. Test the
  port instead: curl -I http://<vip>. A 404 from Traefik default backend still proves
  reachability.
- Keep the pool outside the router DHCP range or you get IP conflicts.
- Ten addresses go fast if every app is its own LoadBalancer. Put Traefik ingress in
  front (it already owns .90) for host-based routing so apps share one VIP.

## Verify and prove load balancing

   kubectl get svc -A | grep LoadBalancer
   kubectl -n metallb-system get ipaddresspool,l2advertisement
   kubectl -n default get endpoints apache

The endpoints list shows the two pod backends behind the VIP. To prove traffic actually
spreads, tag requests and count per pod (query string separates them from health-probe
noise in the logs):

   for i in $(seq 1 30); do curl -s -o /dev/null "http://192.168.12.91/?lbtest=$i"; done
   for p in $(kubectl -n default get pods -l app=apache -o name); do printf "%s  " "$p"; kubectl -n default logs --since=2m "$p" | grep -c lbtest; done

Both pods show a non-zero share summing to the request count (observed 19 on piusb, 11
on giga). Uneven is expected: kube-proxy balances statistically, not strict round robin.

## Ingress (Traefik, host-based routing)

Layer 7 on top of MetalLB. One VIP (.90, owned by Traefik) fronts many apps; Traefik
reads the HTTP Host header and routes to the right ClusterIP service. An app behind
ingress drops its own LoadBalancer VIP and goes back to ClusterIP.

- Traefik is the k3s built-in ingress controller, exposed as a LoadBalancer on .90.
- Ingress resources live in tofu/ingress.tf with ingressClassName traefik:
  - apache.homelab.local -> apache (default ns). apache went from LoadBalancer back to
    ClusterIP, freeing .91 to the pool.
  - grafana.homelab.local -> kube-prometheus-stack-grafana (monitoring ns), port 80.
- An Ingress must live in the SAME namespace as the Service it targets (the grafana
  Ingress is in monitoring, not default).
- DNS: hostnames resolve to .90 via /etc/hosts on the Mac:
  echo "192.168.12.90 apache.homelab.local" | sudo tee -a /etc/hosts
  A router static entry or a Pi-hole/CoreDNS record would make the names LAN-wide.

Checks:

   kubectl get ingress -A
   curl -I http://grafana.homelab.local

Both Ingresses show ADDRESS 192.168.12.90. A 302 to /login from the grafana curl is
success (Grafana redirects unauthenticated requests). Adding another app is one Ingress
block plus one hosts line, no new VIP.

Host-based vs path-based: host routing (apache.homelab.local) needs no app config. Path
routing (one host, a /grafana prefix) would need Grafana root_url and serve_from_sub_path
set, so host-based is the simpler lab choice.

## Related

- 03-architecture.md (nodes)
- 09-storage.md (NAS storage layer)
- 00-roadmap.md (networking brick)
- Next brick: container registry and GitOps (see 00-roadmap.md).
