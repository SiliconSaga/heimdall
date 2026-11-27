# Heimdall — operational notes

Diagnosis recipes and traps from running the stack. Design lives in
[architecture.md](architecture.md); this is the "what bit us" list.

## Diagnosing

**Querying Prometheus without a port-forward.** Go through the API-server proxy, read-only, which also passes the workspace k8s guard:

```bash
ws k8s get --raw '/api/v1/namespaces/heimdall/services/<xr>-kube-promet-prometheus:9090/proxy/api/v1/query?query=…'
```

Range queries need `&`, which the guard refuses. Chain `offset` terms with `label_replace(...) or ...` in one instant query instead. On a sick node metrics-server goes blind first while Prometheus still has cAdvisor data, so prefer Prometheus over `kubectl top` there.

**Pod uptime vs probe uptime locates the fault.** When a pod holds 100% readiness while its probe reads DOWN, the fault is in front of it: Artifactory stayed up while the ingress starved. Compare the Overview dashboard's watched-service row with its "Uptime over range" panel.

**Finding a hidden CPU consumer.** When node CPU far exceeds the sum of pod CPU, read kubelet `/stats/summary` per container, kube-system DaemonSets included. `gke-metrics-agent` hit ~950m on one node, hidden behind kubelet/containerd attribution. `HeimdallNodeCPUStarved` divides per-container PSI by `machine_cpu_cores`, not kube-state-metrics allocatable, because KSM goes blind first on a starved node.

**GKE scrape false positives.** A leftover kubelet Service from a removed stack keeps dead endpoints forever; delete it. `coreDns` scraping is env-conditional because GKE's kube-dns has no `:9153`.

## Loki capacity

- Don't run day-wide `count_over_time` over ingress logs on GKE: it OOM-killed Loki at its 1Gi limit. Keep windows short.
- Ingest outgrew the 5Gi PVC at ~200MB/day, mostly three noisy containers plus OTel attribute metadata. Drop noise at the collector (see the heimdall skill) before growing the PVC. Resizing: [README](../README.md#resizing-a-pvc).

## Dashboards

- **Test on GKE without hydrating:** apply an untracked temporary ConfigMap with its own name, its own dashboard uid and `grafana_dashboard: "1"`. The sidecar loads it in ~1 minute, and ArgoCD neither reverts nor prunes it. Delete it when done.
- Per-node queries need `node!=""`, or the unattributed series joins in.
- The Prometheus datasource uid is the stable `prometheus`, not the release-suffixed name.
- Dashboards are plain ConfigMaps beside the composition, not embedded in it, to avoid escaping every `{{ }}`.
- **Folders (not built yet):** `nestedFolderEnabled` isn't a chart key and is ignored silently. What works is `sidecar.dashboards.folderAnnotation: grafana_folder` plus `provider.foldersFromFilesStructure: true`, then a `grafana_folder` annotation on each ConfigMap.

## Changing rules and the composition

- Run `crossplane composition render` (fixtures in `tests/render/`) before a composition change ships. Backticks inside a backtick-delimited Go raw string once ended it early and silently dropped every self-health rule.
- CrashLoopBackOff pods report `phase=Running`, so key alerts on restarts and readiness, not phase.
- A pod in `CreateContainerConfigError` never reaches Failed, so a Job's `backoffLimit` never counts and it retries forever. One cluster pulled a 265MB image ~38k times in four days.
- `promtool test rules` with synthetic `input_series` (`_` models a vanishing series) would catch rules that can never fire. It still passes against a metric no exporter emits, so it complements live checks. Not wired yet; heimdall is the natural home.
