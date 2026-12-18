# Hello workerd on Azure Container Apps

This example runs a stateless Worker in Cloudflare's published workerd container. Azure Container Apps provides an HTTPS endpoint and scales the app to zero when idle. A BusyBox init container copies the two sample files onto a shared ephemeral volume, so the demo doesn't require a custom image or a container registry. The source files are part of the deployment configuration; don't put secrets in them.

## Run locally

From this directory, with Docker running:

```sh
docker run --rm -p 127.0.0.1:8080:8080 -v "$PWD:/worker:ro" \
  --entrypoint /usr/local/bin/workerd docker.io/cloudflare/workerd:1.20261217.1 \
  serve /worker/config.capnp
```

In another terminal, `curl -fsS http://localhost:8080/` returns `{"message":"Hello from workerd on Azure!"}`. `GET /healthz` returns `ok`.

## Deploy to Azure

Install the Azure CLI, sign in with `az login`, and select the intended subscription. From this directory:

```sh
az bicep install
az provider register --namespace Microsoft.App --wait
az group create --name workerd-hello-rg --location eastus

url=$(az deployment group create --resource-group workerd-hello-rg \
  --name workerd-hello --template-file main.bicep \
  --query properties.outputs.url.value -o tsv)
curl -fsS "$url/"
curl -fsS "$url/healthz"
```

The first request after a period of inactivity can take longer while Azure starts a replica. The init container stages the source files each time a replica starts; its volume is not persistent. To update the Worker, edit `worker.js` and run the same deployment again. For a larger app, bake the source into a [custom workerd image](../../docker/README.md#serve-a-wrangler-project) rather than passing it through the deployment template.

This template does not configure persistent log export. With the `2025-01-01` Azure resource API, omit `appLogsConfiguration` if you don't want to configure a destination: setting `destination` to the literal string `none` is rejected by deployment validation.

The endpoint is public and does not require authentication. Azure usage charges can apply. To remove the demo and its environment, delete its dedicated resource group:

```sh
az group delete --name workerd-hello-rg --yes --no-wait
```
