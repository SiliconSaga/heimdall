#!/usr/bin/env bash
# Offline check of who can reach the platform's own dashboards: Prometheus has
# no login, so only homelab routes it; Grafana is HTTPS-only on gke and takes
# its admin from a Secret; the forum's probe belongs to the forum.
# Needs Docker, the crossplane CLI and yq.
set -euo pipefail
cd "$(dirname "$0")/../.."
fail=0
want() { # $1=label $2=got $3=wanted
    if [[ "$2" != "$3" ]]; then echo "FAIL $1: got '$2', wanted '$3'" >&2; fail=1; fi
}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/heimdall-render.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
for env in gke homelab; do
    crossplane render tests/render/heimdall-xr.yaml crossplane/composition.yaml \
        tests/render/functions.yaml --extra-resources "tests/render/cluster-identity-$env.yaml" > "$tmp/$env.yaml"
done
entrypoints() { # $1=env $2=IngressRoute name
    yq -N 'select(.spec.forProvider.manifest.kind == "IngressRoute" and .spec.forProvider.manifest.metadata.name == "'"$2"'") | .spec.forProvider.manifest.spec.entryPoints | join(",")' "$tmp/$1.yaml" | tr -d '\r'
}
routes() { # $1=env $2=IngressRoute name: how many are rendered, whatever is in them
    yq -N 'select(.spec.forProvider.manifest.kind == "IngressRoute" and .spec.forProvider.manifest.metadata.name == "'"$2"'") | .kind' "$tmp/$1.yaml" | tr -d '\r' | grep -c . || true
}
want "gke grafana entry points"        "$(entrypoints gke grafana)"        "websecure"
want "homelab grafana entry points"    "$(entrypoints homelab grafana)"    "web,websecure"
want "gke prometheus routes"           "$(routes gke prometheus)"          "0"
want "homelab prometheus routes"       "$(routes homelab prometheus)"      "1"
want "homelab prometheus route"        "$(entrypoints homelab prometheus)" "web"
for env in gke homelab; do
    want "$env grafana admin Secret" \
        "$(yq -N 'select(.kind == "Release") | .spec.forProvider.values.grafana.admin.existingSecret | select(. != null)' "$tmp/$env.yaml" | tr -d '\r')" \
        "grafana-admin-credentials"
    want "$env literal admin password" "$(grep -c 'adminPassword:' "$tmp/$env.yaml" || true)" "0"
    want "$env forum probe"            "$(grep -c 'https://forum\.' "$tmp/$env.yaml" || true)" "0"
done
[[ $fail -eq 0 ]] && echo "platform access checks: PASS"
exit $fail
