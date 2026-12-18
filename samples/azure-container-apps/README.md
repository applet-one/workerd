# SQLite-backed Durable Object on Azure Container Apps

This example runs a counter in Cloudflare's published workerd container. The Durable Object executes SQL against a local SQLite database. In workerd's experimental cluster mode, Azure Blob Storage holds the durable state, so workerd can restore the database when a replacement replica starts with an empty disk. Blob Storage is not mounted as a filesystem.

The app has a public HTTPS endpoint and at most one replica. Its peer listener binds to loopback, so this is not a multi-replica or high-availability setup. A BusyBox init container stages the source files in an ephemeral volume so the demo doesn't need a custom image or a container registry. For a larger app, [build a custom workerd image](../../docker/README.md#serve-a-wrangler-project). Don't put secrets in the source files.

## Deploy to Azure

Install the Azure CLI, sign in with `az login`, and select the intended subscription. From this directory:

```sh
az bicep install
az provider register --namespace Microsoft.App --wait
az provider register --namespace Microsoft.Storage --wait
az group create --name workerd-hello-rg --location eastus

# Generate once; keep the value somewhere secure to reuse for redeployments.
cluster_key=$(openssl rand -hex 32)
url=$(az deployment group create --resource-group workerd-hello-rg \
  --name workerd-counter --template-file main.bicep \
  --parameters clusterKey="$cluster_key" \
  --query properties.outputs.url.value -o tsv)
```

The template creates a dedicated storage account with anonymous Blob access disabled. It passes the account key and cluster key to workerd through Container Apps secrets. The storage account key grants access to the whole account, so don't share this account with unrelated workloads. The template does not configure persistent log export. With the `2025-01-01` Azure resource API, omit `appLogsConfiguration` rather than setting `destination` to the literal string `none`.

## Try the counter

```sh
curl -fsS "$url/"            # {"value":0} on a fresh deployment
curl -fsS -X POST "$url/"    # {"value":1}
curl -fsS "$url/"            # {"value":1}, without incrementing
curl -fsS "$url/healthz"     # ok
```

The first request after idle can be slower while Azure starts a replica. To verify recovery with a fresh local disk, delete **only** the Container App (`az containerapp delete -g workerd-hello-rg -n workerd-hello --yes`), redeploy with the same cluster key, and read the count again. Keep the storage account, Blob container, and prefix in place between deployments.

Anyone who can reach the endpoint can increment the counter. Azure compute and storage charges can apply. To remove the app **and its stored state**, delete the dedicated resource group:

```sh
az group delete --name workerd-hello-rg --yes --no-wait
```
