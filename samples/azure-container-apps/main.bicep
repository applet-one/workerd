param location string = resourceGroup().location
param appName string = 'workerd-hello'
@secure()
@minLength(32)
param clusterKey string

var port = 8080
var sourceMount = [{ volumeName: 'source', mountPath: '/worker' }]

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: 'wd${uniqueString(resourceGroup().id, appName)}'
  location: location
  kind: 'StorageV2'
  sku: { name: 'Standard_LRS' }
  properties: {
    allowBlobPublicAccess: false
    allowSharedKeyAccess: true
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
  }
}

resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: storageAccount
  name: 'default'
}

resource stateContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobService
  name: 'workerd-state'
  properties: { publicAccess: 'None' }
}

resource environment 'Microsoft.App/managedEnvironments@2025-01-01' = {
  name: '${appName}-env'
  location: location
  properties: {
    workloadProfiles: [{ name: 'Consumption', workloadProfileType: 'Consumption' }]
  }
}

resource app 'Microsoft.App/containerApps@2025-01-01' = {
  name: appName
  location: location
  properties: {
    environmentId: environment.id
    workloadProfileName: 'Consumption'
    configuration: {
      activeRevisionsMode: 'Single'
      secrets: [
        { name: 'cluster-key', value: clusterKey }
        { name: 'storage-key', value: storageAccount.listKeys().keys[0].value }
      ]
      ingress: {
        external: true
        targetPort: port
        allowInsecure: false
      }
    }
    template: {
      scale: { minReplicas: 0, maxReplicas: 1 }
      volumes: [{ name: 'source', storageType: 'EmptyDir' }]
      // The init container stages the two sample files without building a custom image.
      initContainers: [
        {
          name: 'stage-source'
          image: 'docker.io/library/busybox:1.37.0'
          command: ['/bin/sh', '-ec']
          args: [
            'umask 022; printf "%s" "$CONFIG" > /worker/config.capnp; printf "%s" "$WORKER" > /worker/worker.js'
          ]
          env: [
            { name: 'CONFIG', value: loadTextContent('config.capnp') }
            { name: 'WORKER', value: loadTextContent('worker.js') }
          ]
          resources: { cpu: json('0.25'), memory: '0.5Gi' }
          volumeMounts: sourceMount
        }
      ]
      containers: [
        {
          name: 'workerd'
          image: 'docker.io/cloudflare/workerd:1.20261217.1'
          command: ['/usr/local/bin/workerd']
          args: ['serve', '--experimental', '/worker/config.capnp']
          env: [
            { name: 'WORKERD_CLUSTER_BUCKET', value: 'az://${stateContainer.name}/counter' }
            { name: 'WORKERD_CLUSTER_KEY', secretRef: 'cluster-key' }
            { name: 'AZURE_STORAGE_ACCOUNT', value: storageAccount.name }
            { name: 'AZURE_STORAGE_KEY', secretRef: 'storage-key' }
          ]
          resources: { cpu: json('0.25'), memory: '0.5Gi' }
          volumeMounts: sourceMount
          probes: [
            { type: 'Readiness', httpGet: { path: '/healthz', port: port } }
          ]
        }
      ]
    }
  }
}

output url string = 'https://${app.properties.configuration.ingress.fqdn}'
