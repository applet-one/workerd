# SQLite-backed Durable Object on Azure Container Apps

This example runs a counter in Cloudflare's published workerd container. The Durable Object executes SQL against a local SQLite database. In workerd's experimental cluster mode, Azure Blob Storage holds the durable state, so workerd can restore the database when a replacement replica starts with an empty disk. Blob Storage is not mounted as a filesystem.

The same Dockerfile and deployment template work on both standard Azure Container Apps (using the Consumption workload profile) and [Azure Container Apps express](https://learn.microsoft.com/azure/container-apps/express-overview). The Dockerfile packages your `worker.js` and `config.capnp` into the workerd image. It doesn't need an init container, which Express doesn't support. Don't put secrets in the source files.

The app has a public HTTPS endpoint and at most one replica. Its peer listener binds to loopback, so this is not a multi-replica or high-availability setup.

## Deploy to Azure

Install the Azure CLI and Docker with Buildx, sign in with `az login`, and select the intended subscription. From this directory, build and push the image to a dedicated Azure Container Registry:

```sh
az bicep install
az provider register --namespace Microsoft.App --wait
az provider register --namespace Microsoft.Storage --wait
az provider register --namespace Microsoft.ContainerRegistry --wait

suffix=$(openssl rand -hex 6)
resource_group="workerd-hello-$suffix"
registry_name="wdcounter$suffix"
image_tag=v1
az group create --name "$resource_group" --location eastus
registry_server=$(az acr create --resource-group "$resource_group" \
  --name "$registry_name" --sku Basic --admin-enabled true \
  --query loginServer -o tsv)
az acr login --name "$registry_name"
docker buildx build --platform linux/amd64 --provenance=false --push \
  --tag "$registry_server/workerd-counter:$image_tag" .
```

Choose the environment mode before the first deployment. Use `WorkloadProfiles` for standard Container Apps or `Express` for Container Apps express. To try both, use separate resource groups.

```sh
environment_mode=WorkloadProfiles  # Change to Express for Container Apps express.
app_name=workerd-hello
# Generate once; keep the value somewhere secure to reuse for redeployments.
cluster_key=$(openssl rand -hex 32)

deploy() {
  az deployment group create --resource-group "$resource_group" \
    --name "$app_name" --template-file main.bicep \
    --parameters environmentMode="$environment_mode" appName="$app_name" \
      registryName="$registry_name" imageTag="$image_tag" clusterKey="$cluster_key" \
    --query properties.outputs.url.value -o tsv
}
url=$(deploy)
```

The template creates a dedicated storage account with anonymous Blob access disabled. It uses Container Apps secrets for the cluster key, the storage account key, and the registry password. The storage and registry credentials grant broad access to their respective resources, so keep both resources dedicated to the sample. The template does not configure persistent log export.

To deploy code changes, rebuild and push with a new `image_tag`, then rerun `url=$(deploy)`.

## Try the counter

```sh
curl -fsS "$url/"            # {"value":0} on a fresh deployment
curl -fsS -X POST "$url/"    # {"value":1}
curl -fsS "$url/"            # {"value":1}, without incrementing
curl -fsS "$url/healthz"     # ok
```

The first request after idle can be slower while Azure starts a replica. To verify recovery with a fresh local disk, delete **only** the Container App, then deploy a replacement with a different app name. Keep the same cluster key, resource group, and environment mode so the replacement uses the same Blob state:

```sh
az containerapp delete --resource-group "$resource_group" --name "$app_name" --yes
app_name=workerd-replacement
url=$(deploy)
curl -fsS "$url/"            # {"value":1} after the requests above
```

Anyone who can reach the endpoint can increment the counter. Azure compute, registry, and storage charges can apply. To remove the app, registry, and stored state, delete the dedicated resource group:

```sh
az group delete --name "$resource_group" --yes --no-wait
```
