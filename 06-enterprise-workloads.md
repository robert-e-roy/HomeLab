# Typical Enterprise Kubernetes Workloads

A map of the workload patterns you meet in corporate clusters, written against the
ecommerce stack you already know (Magento, Redis, search, queues, workers, load
balancing). The theme: Kubernetes does not invent new tiers, it gives each tier of a
system you have already built a named controller. Once you see which controller fits
which lifecycle, the rest is detail.

## The organizing idea: controller matches lifecycle

Every workload runs under a controller, and you pick the controller by how the process
lives and dies, not by what language it is written in.

| Lifecycle | Controller | Ecommerce example |
|-----------|-----------|-------------------|
| Stateless, runs forever, scales horizontally | Deployment | Magento web and catalog API |
| Stateful, stable identity, ordered, own storage | StatefulSet | Redis, MySQL, Elasticsearch, Kafka |
| Long-running consumer of a queue | Deployment (often KEDA-scaled) | Order fulfillment, email, image resize |
| Runs once to completion, then exits | Job | Nightly reindex, one-off data migration |
| Runs on a schedule | CronJob | Price update, report export, cache warm |
| One copy on every node | DaemonSet | Log shipper, metrics agent, security agent |

The most common beginner mistake is a lifecycle mismatch: putting a finite task in a
Deployment. The task finishes, exits, and the Deployment restarts it forever, endless
Completed-then-restart churn. A thing that ends wants a Job. A thing that stays up
wants a Deployment.

## 1. Stateless web and API tier — Deployment

The front of an ecommerce site: the Magento storefront, the product and catalog API,
the cart and checkout services. No local state, any replica can serve any request, so
you scale horizontally behind a load balancer. At Copious this was your web nodes
behind the dynamic load balancer.

In Kubernetes:

- Deployment with N replicas, spread across nodes.
- Service in front for a stable virtual IP and load balancing.
- HorizontalPodAutoscaler to add and remove replicas on CPU or request rate, this is
  where Siege-style load testing informs the thresholds.
- Ingress for external HTTP routing and TLS.

This is the tier you already built by hand with VMs and a load balancer. Kubernetes
just makes the replica count and the balancing declarative.

## 2. Stateful services — StatefulSet

The data tier: the Redis session and cache cluster, the MySQL or MariaDB catalog
database, Elasticsearch or OpenSearch for product search, Kafka for the order event
log. These need what stateless pods do not: a stable network identity per instance,
ordered startup and shutdown, and their own persistent storage that follows the pod.

In Kubernetes:

- StatefulSet gives each pod a stable name and a stable DNS entry (redis-0, redis-1).
- A headless Service for direct per-pod addressing (replication, clustering).
- A PersistentVolumeClaim per pod, backed by real storage (in your lab, the Synology).

Important corporate reality: many shops deliberately do NOT run their primary database
in Kubernetes. They point the cluster at a managed database outside it (RDS, Cloud
SQL) and keep only the stateless and worker tiers in k8s. Running stateful systems
well in k8s is possible but demanding (backups, failover, storage performance), so the
pattern is often stateless-in-cluster, state-outside-cluster. Your Copious Redis and
Magento DB would map to this debate directly.

## 3. Background workers and async processing — Deployment, queue-driven

Behind every checkout is a fan of asynchronous work: order fulfillment, payment
capture and reconciliation, confirmation emails, inventory sync, image and thumbnail
generation, search index updates. These consume from a queue (RabbitMQ, SQS, Kafka)
rather than serve HTTP.

In Kubernetes:

- Deployment of worker pods, each a long-running consumer pulling from the queue.
- Scale by queue depth, not CPU, using KEDA (Kubernetes Event-Driven Autoscaling):
  queue has 10,000 messages, scale workers up, queue drains, scale to zero.
- No Service needed if nothing calls them inbound, they reach out to the broker.

This decouples the fast path (take the order, return 200) from the slow path (do the
fulfillment work), the pattern you know from ecommerce, now expressed as a scalable
worker Deployment.

## 4. Batch and scheduled work — Job and CronJob

The clockwork of a platform: nightly catalog reindex, morning price and promotion
updates, end-of-day sales reports, data exports and ETL to the warehouse, cache
warming before a sale, cleanup of stale carts and sessions.

In Kubernetes:

- Job runs a pod to completion once and records success or failure. Right for a
  one-off migration or an on-demand reindex.
- CronJob creates Jobs on a schedule, the k8s-native cron. Right for the nightly and
  hourly jobs.

Conceptually this is the ETL and batch world you have lived in for decades, your
CMVC-to-ClearCase sync loop would be a Job or CronJob here, just wrapped in a
container and scheduled by the cluster instead of a host crontab.

## 5. Per-node agents — DaemonSet

Some things must run once on every node, not scaled by load but by node count: log
collectors (Fluent Bit, Filebeat), metrics exporters (node-exporter, the Datadog or
Prometheus agent), the CNI and CSI plugins, security and compliance agents.

In Kubernetes:

- DaemonSet guarantees exactly one pod per node, and automatically adds one when a new
  node joins.

In an ecommerce cluster this is the observability and security substrate: every node
ships its logs and metrics the same way, no node left unmonitored.

## 6. The edge — Ingress, gateway, service mesh

The front door: TLS termination, routing /catalog and /cart and /checkout to the right
services, rate limiting, WAF, and increasingly a service mesh (Istio, Linkerd) for
mutual TLS and traffic shaping between services.

In Kubernetes:

- An Ingress controller (nginx, Traefik, which your k3s already runs) does HTTP routing
  and TLS.
- An API gateway or mesh adds auth, rate limiting, retries, and canary routing.

This is the dynamic load balancing and routing tier you operated at Copious, now a
first-class, declarative layer of the cluster.

## Cross-cutting concerns (true of every tier)

- Config and secrets: ConfigMap for non-secret config, Secret for keys and passwords,
  often fed from an external secrets manager (Vault, cloud secrets).
- Storage: PVC and StatefulSet for stateful pods, object storage (S3) plus a CDN for
  product images and static assets, those rarely live in the cluster.
- Autoscaling at three levels: HPA scales pods, Cluster Autoscaler scales nodes, KEDA
  scales on events and queue depth.
- Resilience: multiple replicas, PodDisruptionBudgets to limit voluntary downtime,
  anti-affinity to spread replicas across nodes and zones, rolling updates gated by
  readiness probes so a bad version cannot take traffic.
- Delivery: Helm charts to package, GitOps (Argo CD, Flux) to deploy from Git,
  blue-green and canary rollouts to release safely.
- Observability: Prometheus and Grafana for metrics, a logging pipeline, and
  distributed tracing across services.

## Putting it together: an ecommerce platform on Kubernetes

A single request walks the whole map:

1. Traffic hits the Ingress or gateway (TLS, routing, rate limit).
2. It reaches the stateless web and API Deployments, autoscaled by HPA.
3. Those read and write Redis (cache and sessions) and the catalog DB, and query
   Elasticsearch for search, the StatefulSet or external-managed data tier.
4. Placing an order drops an event on Kafka or a queue.
5. Worker Deployments consume the queue and do fulfillment, payment, email, inventory,
   scaled by KEDA on queue depth.
6. CronJobs run the nightly reindex, price updates, and reports.
7. DaemonSets on every node ship logs and metrics the entire time.

You have built most of these tiers before with VMs, load balancers, and cron. The
shift to Kubernetes is not new architecture, it is declaring each tier as a controller
whose lifecycle matches the work: Deployment for the always-on, StatefulSet for the
data, Job and CronJob for the batch, DaemonSet for the per-node, all versioned in Git.

## Where your own workloads fit

- A persistent agent or MCP server that listens and loops: Deployment, plus a Service
  if it accepts inbound calls.
- An agent that runs a task and exits: Job.
- An agent that runs on a schedule: CronJob.
- A queue-fed swarm of agent workers: Deployment, KEDA-scaled on the queue.
- Model inference itself: not a cluster pod on this hardware (CPU-only nodes), the
  agents call out to the Mac (Ollama) or the cloud. The cluster orchestrates the glue,
  the inference host does the thinking.
