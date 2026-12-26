# Grafana admin credentials

Grafana has one local account, `admin`: the break-glass login, kept when SSO arrives. Its password is generated into OpenBao at `secret/heimdall/grafana` by the realm's `openbao-seeds`, and External Secrets delivers it as the Secret `grafana-admin-credentials`. The general model is in nidavellir `docs/secrets-management.md`.

## Read it

```bash
kubectl get secret grafana-admin-credentials -n heimdall -o jsonpath='{.data.admin-password}' | base64 -d
```

## A cluster that does not have it yet

Seed OpenBao before syncing Heimdall, from the nordri checkout: `./openbao-configure.sh <gke|homelab> <realm>`. Without the Secret the new Grafana pod cannot start; an older pod keeps serving.

## Rotate it

Grafana reads the password only when it creates the user. It has no persistent volume, so every pod start creates the user again.

1. **Keep the current password**, because OpenBao is about to lose it: `GRAFANA_PW_OLD=$(kubectl get secret grafana-admin-credentials -n heimdall -o jsonpath='{.data.admin-password}' | base64 -d)`
2. Write the new value to OpenBao, and wait for the ExternalSecret to refresh (up to an hour).
3. Restart the Grafana deployment.
4. Check that the old password is refused.

**If Grafana is ever given a volume, a restart stops being enough** and the password must also be reset with `grafana-cli admin reset-admin-password`.

## Check it

The password that was replaced must be refused; a new Secret alone does not prove that. After a rotation that is `$GRAFANA_PW_OLD`. On the first move off the chart default it is `admin`.

```bash
printf 'user = "admin:%s"\n' "${GRAFANA_PW_OLD:-admin}" | curl -s -o /dev/null -w '%{http_code}\n' --config - https://grafana.<domain>/api/org   # 401
```
