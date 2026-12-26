# Grafana admin credentials

Grafana has one local account, `admin`: the break-glass login, kept when SSO arrives. Its password is generated into OpenBao at `secret/heimdall/grafana` by the realm's `openbao-seeds`, and External Secrets delivers it as the Secret `grafana-admin-credentials`. The general model is in nidavellir `docs/secrets-management.md`.

## Read it

```bash
kubectl get secret grafana-admin-credentials -n heimdall -o jsonpath='{.data.admin-password}' | base64 -d
```

## A cluster that does not have it yet

Seed OpenBao before syncing Heimdall, from the nordri checkout: `./openbao-configure.sh <gke|homelab> <realm>`. Without the Secret the new Grafana pod cannot start; an older pod keeps serving.

## Rotate it

Grafana reads the password only when it creates the user. It has no persistent volume, so every pod start creates the user again: write the new value to OpenBao, wait for the ExternalSecret to refresh (up to an hour), then restart the Grafana deployment. **If Grafana is ever given a volume, a restart stops being enough** and the password must also be reset with `grafana-cli admin reset-admin-password`.

## Check it

The old password must be refused. A new Secret alone does not prove that.

```bash
curl -s -o /dev/null -w '%{http_code}\n' -u admin:admin https://grafana.<domain>/api/org   # 401
```
