param location string = resourceGroup().location
param deploymentName string = 'workerd-hello'
param appName string = deploymentName
@allowed(['WorkloadProfiles', 'Express'])
param environmentMode string = 'WorkloadProfiles'
param registryName string
param imageTag string
@secure()
@minLength(32)
param clusterKey string

var port = 8080
var express = environmentMode == 'Express'

resource registry 'Microsoft.ContainerRegistry/registries@2023-07-01' existing = {
  name: registryName
}

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: 'wd${uniqueString(resourceGroup().id, deploymentName)}'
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

resource environment 'Microsoft.App/managedEnvironments@2026-07-01' = {
  name: '${deploymentName}-env'
  location: location
  properties: {
    environmentMode: environmentMode
    ...(!express
      ? {
          workloadProfiles: [{ name: 'Consumption', workloadProfileType: 'Consumption' }]
        }
      : {})
  }
}

resource app 'Microsoft.App/containerApps@2026-07-01' = {
  name: appName
  location: location
  properties: {
    environmentId: environment.id
    ...(!express ? { workloadProfileName: 'Consumption' } : {})
    configuration: {
      activeRevisionsMode: 'Single'
      registries: [
        {
          server: registry.properties.loginServer
          username: registry.listCredentials().username
          passwordSecretRef: 'registry-password'
        }
      ]
      secrets: [
        { name: 'registry-password', value: registry.listCredentials().passwords[0].value }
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
      containers: [
        {
          name: 'workerd'
          image: '${registry.properties.loginServer}/workerd-counter:${imageTag}'
          env: [
            { name: 'WORKERD_CLUSTER_BUCKET', value: 'az://${stateContainer.name}/counter' }
            { name: 'WORKERD_CLUSTER_KEY', secretRef: 'cluster-key' }
            { name: 'AZURE_STORAGE_ACCOUNT', value: storageAccount.name }
            { name: 'AZURE_STORAGE_KEY', secretRef: 'storage-key' }
          ]
          resources: { cpu: json('0.25'), memory: '0.5Gi' }
          probes: [
            { type: 'Readiness', httpGet: { path: '/healthz', port: port } }
          ]
        }
      ]
    }
  }
}

output url string = 'https://${app.properties.configuration.ingress.fqdn}'
