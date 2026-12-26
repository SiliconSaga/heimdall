# Grafana admin credentials

Grafana has one local account, `admin`: the break-glass login, kept when SSO arrives. Its password is generated into OpenBao at `secret/heimdall/grafana` by the realm's `openbao-seeds`, and External Secrets delivers it as the Secret `grafana-admin-credentials`. The general model is in nidavellir `docs/secrets-management.md`.

## Read it

```bash
kubectl get secret grafana-admin-credentials -n heimdall -o jsonpath='{.data.admin-password}' | base64 -d
```

## A cluster that does not have it yet

Seed OpenBao before syncing Heimdall, from the nordri checkout: `./openbao-configure.sh <gke|homelab> <realm>`. Without the Secret the new Grafana pod cannot start; an older pod keeps serving.

## Rotate it

Grafana reads the password only when it creates the user. It has no persistent volume, so every pod start creates the user again, and a restart is all a rotation needs. **If Grafana is ever given a volume, that stops being true** and the password must also be reset with `grafana-cli admin reset-admin-password`.

Run this in one shell. The password travels on stdin, never in an argument.

```bash
GRAFANA_PW=$(openssl rand -base64 32)
ROOT_TOKEN=$(kubectl get secret openbao-init -n openbao -o jsonpath='{.data.root_token}' | base64 -d)
printf '%s\n%s' "$ROOT_TOKEN" "$GRAFANA_PW" | kubectl exec -i -n openbao openbao-0 -- sh -c 'read -r BAO_TOKEN; export BAO_TOKEN; bao kv put secret/heimdall/grafana admin-password=-'
kubectl annotate externalsecret grafana-admin-credentials -n heimdall force-sync="$(date +%s)" --overwrite
```

Wait until this prints `same`, or the restart brings the old password back:

```bash
[ "$(kubectl get secret grafana-admin-credentials -n heimdall -o jsonpath='{.data.admin-password}' | base64 -d)" = "$GRAFANA_PW" ] && echo same || echo "not yet"
```

Then restart, and wait for the old pod to be replaced:

```bash
kubectl rollout restart deployment -n heimdall -l app.kubernetes.io/name=grafana
kubectl rollout status deployment -n heimdall -l app.kubernetes.io/name=grafana --timeout=5m
```

## Check it

Log in with the value you just wrote, not with one read back from the Secret. The account has one password, so `200` here means every earlier one is refused.

```bash
printf 'user = "admin:%s"\n' "$GRAFANA_PW" | curl -s -o /dev/null -w '%{http_code}\n' --config - https://grafana.<domain>/api/org
```
