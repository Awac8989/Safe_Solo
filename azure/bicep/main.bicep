@description('Ten du an (chu thuong, khong dau cach)')
param projectName string = 'safesolo'

@description('Moi truong trien khai')
@allowed(['dev', 'staging', 'prod'])
param environmentName string = 'prod'

@description('Region Azure (kiem tra Azure Policy cua Student truoc khi chon)')
param location string = resourceGroup().location

@description('Region rieng cho Azure Static Web Apps (Azure chi ho tro 5 region nay cho SWA)')
@allowed(['eastasia', 'eastus2', 'westus2', 'centralus', 'westeurope'])
param staticWebAppLocation string = 'eastasia'

@description('Che do trien khai: vm = Azure VM Ubuntu (khuyen nghi cho Student) | container-apps = Azure Container Apps + Static Web Apps')
@allowed(['vm', 'container-apps'])
param deployMode string = 'vm'

@description('Kich thuoc may ao Azure VM (Standard_B1s thuoc goi mien phi 750h/thang)')
param vmSize string = 'Standard_B1s'

@description('Ten dang nhap SSH tren Azure VM')
param adminUsername string = 'azureuser'

@description('Khoa cong khai SSH (noi dung file id_rsa.pub hoac id_ed25519.pub) khi deployMode = vm')
param sshPublicKey string = ''

@description('Nhan DNS mien phi *.cloudapp.azure.com cho Public IP (de trong se tu tao theo uniqueString)')
param dnsLabelPrefix string = '${projectName}-${uniqueString(resourceGroup().id)}'

@description('Cho phep truy cap doc blob cong khai cho anh/voice (neu Azure Policy chan, backend tu proxy qua /uploads)')
param allowBlobPublicAccess bool = true

@description('Image Docker cua Backend khi dung che do container-apps (co the dung ghcr.io mien phi)')
param backendContainerImage string = 'ghcr.io/awac8989/safesolo-backend:latest'

@secure()
param mongoDbUri string = ''

@secure()
param jwtSecret string = ''

@secure()
param dataEncryptionKey string = ''

@secure()
param telegramBotToken string = ''

var uniqueSuffix = take(uniqueString(resourceGroup().id), 6)
var storageAccountName = toLower(take('${replace(projectName, '-', '')}${environmentName}${uniqueSuffix}', 24))

// 1. Azure Storage Account (5GB Blob Storage mien phi cho Azure for Students)
resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: storageAccountName
  location: location
  sku: {
    name: 'Standard_LRS'
  }
  kind: 'StorageV2'
  properties: {
    accessTier: 'Hot'
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: allowBlobPublicAccess
    supportsHttpsTrafficOnly: true
  }
}

resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: storageAccount
  name: 'default'
  properties: {
    cors: {
      corsRules: [
        {
          allowedOrigins: ['*']
          allowedMethods: ['GET', 'HEAD', 'OPTIONS']
          allowedHeaders: ['*']
          exposedHeaders: ['*']
          maxAgeInSeconds: 3600
        }
      ]
    }
  }
}

resource uploadsContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobService
  name: 'uploads'
  properties: {
    publicAccess: allowBlobPublicAccess ? 'Blob' : 'None'
  }
}

resource backupsContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobService
  name: 'backups'
  properties: {
    publicAccess: 'None'
  }
}

// 2A. Che do VM: VNet + NSG + Public IP (DNS mien phi) + Ubuntu 24.04 VM
resource nsg 'Microsoft.Network/networkSecurityGroups@2023-11-01' = if (deployMode == 'vm') {
  name: '${projectName}-${environmentName}-nsg'
  location: location
  properties: {
    securityRules: [
      {
        name: 'AllowSSH'
        properties: {
          priority: 1000
          protocol: 'Tcp'
          access: 'Allow'
          direction: 'Inbound'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
      {
        name: 'AllowHTTP'
        properties: {
          priority: 1010
          protocol: 'Tcp'
          access: 'Allow'
          direction: 'Inbound'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '80'
        }
      }
      {
        name: 'AllowHTTPS'
        properties: {
          priority: 1020
          protocol: 'Tcp'
          access: 'Allow'
          direction: 'Inbound'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '443'
        }
      }
    ]
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2023-11-01' = if (deployMode == 'vm') {
  name: '${projectName}-${environmentName}-vnet'
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: ['10.30.0.0/16']
    }
    subnets: [
      {
        name: 'default'
        properties: {
          addressPrefix: '10.30.1.0/24'
          networkSecurityGroup: {
            id: nsg.id
          }
        }
      }
    ]
  }
}

resource publicIp 'Microsoft.Network/publicIPAddresses@2023-11-01' = if (deployMode == 'vm') {
  name: '${projectName}-${environmentName}-pip'
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
    dnsSettings: {
      domainNameLabel: dnsLabelPrefix
    }
  }
}

resource nic 'Microsoft.Network/networkInterfaces@2023-11-01' = if (deployMode == 'vm') {
  name: '${projectName}-${environmentName}-nic'
  location: location
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          privateIPAllocationMethod: 'Dynamic'
          publicIPAddress: {
            id: publicIp.id
          }
          subnet: {
            id: vnet.properties.subnets[0].id
          }
        }
      }
    ]
  }
}

resource vm 'Microsoft.Compute/virtualMachines@2024-03-01' = if (deployMode == 'vm') {
  name: '${projectName}-${environmentName}-vm'
  location: location
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    osProfile: {
      computerName: '${projectName}-vm'
      adminUsername: adminUsername
      linuxConfiguration: {
        disablePasswordAuthentication: true
        ssh: {
          publicKeys: [
            {
              path: '/home/${adminUsername}/.ssh/authorized_keys'
              keyData: sshPublicKey
            }
          ]
        }
      }
    }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: 'ubuntu-24_04-lts'
        sku: 'server'
        version: 'latest'
      }
      osDisk: {
        createOption: 'FromImage'
        diskSizeGB: 30
        managedDisk: {
          storageAccountType: 'StandardSSD_LRS'
        }
      }
    }
    networkProfile: {
      networkInterfaces: [
        {
          id: nic.id
        }
      ]
    }
  }
}

// 2B. Che do Cloud-Native: Log Analytics + Azure Container Apps + Azure Static Web Apps
resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2023-09-01' = if (deployMode == 'container-apps') {
  name: '${projectName}-${environmentName}-logs'
  location: location
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 30
  }
}

resource acaEnv 'Microsoft.App/managedEnvironments@2024-03-01' = if (deployMode == 'container-apps') {
  name: '${projectName}-${environmentName}-env'
  location: location
  properties: {
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: logAnalytics.properties.customerId
        sharedKey: logAnalytics.listKeys().primarySharedKey
      }
    }
  }
}

resource backendApp 'Microsoft.App/containerApps@2024-03-01' = if (deployMode == 'container-apps') {
  name: '${projectName}-backend-${environmentName}'
  location: location
  properties: {
    managedEnvironmentId: acaEnv.id
    configuration: {
      ingress: {
        external: true
        targetPort: 4000
        transport: 'auto'
        allowInsecure: false
      }
      secrets: [
        { name: 'mongodb-uri', value: mongoDbUri }
        { name: 'jwt-secret', value: jwtSecret }
        { name: 'data-enc-key', value: dataEncryptionKey }
        { name: 'telegram-token', value: telegramBotToken }
        {
          name: 'azure-storage-conn'
          value: 'DefaultEndpointsProtocol=https;AccountName=${storageAccount.name};AccountKey=${storageAccount.listKeys().keys[0].value};EndpointSuffix=${environment().suffixes.storage}'
        }
      ]
    }
    template: {
      containers: [
        {
          name: 'safesolo-backend'
          image: backendContainerImage
          resources: {
            cpu: json('0.5')
            memory: '1Gi'
          }
          env: [
            { name: 'NODE_ENV', value: 'production' }
            { name: 'PORT', value: '4000' }
            { name: 'TZ', value: 'Asia/Ho_Chi_Minh' }
            { name: 'MONGODB_URI', secretRef: 'mongodb-uri' }
            { name: 'MONGODB_DB_NAME', value: 'Safesolo' }
            { name: 'JWT_SECRET', secretRef: 'jwt-secret' }
            { name: 'JWT_EXPIRES_IN', value: '30d' }
            { name: 'DATA_ENCRYPTION_KEY_ID', value: 'primary' }
            { name: 'DATA_ENCRYPTION_KEY', secretRef: 'data-enc-key' }
            { name: 'CORS_ORIGINS', value: '*' }
            { name: 'AZURE_STORAGE_CONNECTION_STRING', secretRef: 'azure-storage-conn' }
            { name: 'AZURE_STORAGE_CONTAINER', value: 'uploads' }
            { name: 'AZURE_STORAGE_PROXY_UPLOADS', value: 'auto' }
            { name: 'TELEGRAM_BOT_TOKEN', secretRef: 'telegram-token' }
            { name: 'ENABLE_TELEGRAM_POLLING', value: 'true' }
            { name: 'ALLOW_OTP_PREVIEW', value: 'false' }
          ]
        }
      ]
      scale: {
        minReplicas: 1
        maxReplicas: 1
      }
    }
  }
}

resource staticWebApp 'Microsoft.Web/staticSites@2023-12-01' = if (deployMode == 'container-apps') {
  name: '${projectName}-webadmin-${environmentName}'
  location: staticWebAppLocation
  sku: {
    name: 'Free'
    tier: 'Free'
  }
  properties: {}
}

output storageAccountName string = storageAccount.name
output vmPublicIp string = deployMode == 'vm' ? publicIp.properties.ipAddress : ''
output vmFqdn string = deployMode == 'vm' ? publicIp.properties.dnsSettings.fqdn : ''
output backendContainerAppFqdn string = deployMode == 'container-apps' ? backendApp.properties.configuration.ingress.fqdn : ''
output staticWebAppHostname string = deployMode == 'container-apps' ? staticWebApp.properties.defaultHostname : ''
