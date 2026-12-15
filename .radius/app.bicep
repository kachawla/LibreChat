extension radius

param environment string

@secure()
param mongoDbPassword string

@secure()
@minLength(64)
@maxLength(64)
@description('Exactly 64 hexadecimal characters. Preserve this value for the lifetime of encrypted application data.')
param credsKey string

@secure()
@minLength(32)
@maxLength(32)
@description('Exactly 32 hexadecimal characters. Preserve this value for existing encrypted credentials.')
param credsIv string

@secure()
@minLength(32)
param jwtSecret string

@secure()
@minLength(32)
param jwtRefreshSecret string

@secure()
@minLength(32)
param adminSessionSecret string

@secure()
param registryUsername string

@secure()
param registryPassword string

resource librechatApp 'Radius.Core/applications@2025-08-01-preview' = {
  name: 'librechat'
  properties: {
    environment: environment
  }
}

resource mongoCredentials 'Radius.Security/secrets@2025-08-01-preview' = {
  name: 'mongodb-mongodb-credentials'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: 'api/db/connect.js#L11'
    kind: 'generic'
    data: {
      password: {
        value: mongoDbPassword
      }
    }
  }
}

resource mongoDb 'Radius.Data/mongoDatabases@2025-08-01-preview' = {
  name: 'mongodb'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: 'api/db/connect.js#L11'
    database: 'LibreChat'
  }
  dependsOn: [
    mongoCredentials
  ]
}

resource bedrockModel 'Radius.AI/models@2025-08-01-preview' = {
  name: 'bedrock'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: 'packages/api/src/endpoints/bedrock/initialize.ts#L106'
  }
}

resource appSecrets 'Radius.Security/secrets@2025-08-01-preview' = {
  name: 'librechat-secrets'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: 'packages/api/src/credentials.ts#L374'
    kind: 'generic'
    data: {
      credsKey: {
        value: credsKey
      }
      credsIv: {
        value: credsIv
      }
      jwtSecret: {
        value: jwtSecret
      }
      jwtRefreshSecret: {
        value: jwtRefreshSecret
      }
      adminSessionSecret: {
        value: adminSessionSecret
      }
    }
  }
}

resource registryCreds 'Radius.Security/secrets@2025-08-01-preview' = {
  name: 'radius-ghcr-registry-creds'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: '.radius/app.bicep'
    data: {
      username: {
        value: registryUsername
      }
      password: {
        value: registryPassword
      }
    }
  }
}

resource apiImage 'Radius.Compute/containerImages@2025-08-01-preview' = {
  name: 'api-image'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: 'Dockerfile#L4'
    build: {
      source: 'git::https://github.com/kachawla/LibreChat.git?ref=44766c7cd28cc4debb186145320bbb13b8da2948'
      platforms: [
        'linux/amd64'
      ]
    }
  }
  dependsOn: [
    registryCreds
  ]
}

resource imagesData 'Radius.Compute/persistentVolumes@2025-08-01-preview' = {
  name: 'images'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: 'docker-compose.yml#L40'
    sizeInGib: 10
  }
}

resource uploadsData 'Radius.Compute/persistentVolumes@2025-08-01-preview' = {
  name: 'uploads'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: 'docker-compose.yml#L41'
    sizeInGib: 10
  }
}

resource skillData 'Radius.Compute/persistentVolumes@2025-08-01-preview' = {
  name: 'skill'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: 'docker-compose.yml#L43'
    sizeInGib: 10
  }
}

resource librechatData 'Radius.Compute/persistentVolumes@2025-08-01-preview' = {
  name: 'librechat-data'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: 'docker-compose.yml#L44'
    sizeInGib: 10
  }
}

resource apiContainer 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'api'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: 'api/server/index.js#L650'
    connections: {
      mongo: {
        source: mongoDb.id
      }
      bedrock: {
        source: bedrockModel.id
        disableDefaultEnvVars: true
      }
    }
    volumes: {
      images: {
        persistentVolume: {
          resourceId: imagesData.id
          accessMode: 'ReadWriteOnce'
        }
      }
      uploads: {
        persistentVolume: {
          resourceId: uploadsData.id
          accessMode: 'ReadWriteOnce'
        }
      }
      skill: {
        persistentVolume: {
          resourceId: skillData.id
          accessMode: 'ReadWriteOnce'
        }
      }
      data: {
        persistentVolume: {
          resourceId: librechatData.id
          accessMode: 'ReadWriteOnce'
        }
      }
      mongoCa: {
        secretName: '${length(mongoDb.name) <= 43 && mongoDb.name == toLower(mongoDb.name) ? mongoDb.name : '${toLower(take(mongoDb.name, 29))}-${uniqueString(mongoDb.name)}'}-mongodb-rds-ca'
      }
    }
    containers: {
      api: {
        image: apiImage.properties.imageReference
        env: {
          HOST: {
            value: '0.0.0.0'
          }
          PORT: {
            value: '3080'
          }
          NODE_ENV: {
            value: 'production'
          }
          TRUST_PROXY: {
            value: '0'
          }
          MONGO_URI: {
            value: '$(CONNECTION_MONGO_CONNECTIONSTRING)&tlsCAFile=/etc/ssl/rds/mongodb/ca.pem'
          }
          DOMAIN_CLIENT: {
            value: 'http://localhost'
          }
          DOMAIN_SERVER: {
            value: 'http://localhost'
          }
          ADMIN_PANEL_URL: {
            value: 'http://admin.localhost'
          }
          LIBRECHAT_TEMP_CREDENTIALS_PATH: {
            value: '/app/data/.env.temp'
          }
          CREDS_KEY: {
            valueFrom: {
              secretKeyRef: {
                secretName: appSecrets.name
                key: 'credsKey'
              }
            }
          }
          CREDS_IV: {
            valueFrom: {
              secretKeyRef: {
                secretName: appSecrets.name
                key: 'credsIv'
              }
            }
          }
          JWT_SECRET: {
            valueFrom: {
              secretKeyRef: {
                secretName: appSecrets.name
                key: 'jwtSecret'
              }
            }
          }
          JWT_REFRESH_SECRET: {
            valueFrom: {
              secretKeyRef: {
                secretName: appSecrets.name
                key: 'jwtRefreshSecret'
              }
            }
          }
          ALLOW_EMAIL_LOGIN: {
            value: 'true'
          }
          ALLOW_REGISTRATION: {
            value: 'true'
          }
          ALLOW_PASSWORD_RESET: {
            value: 'false'
          }
          OPENAI_API_KEY: {
            value: 'user_provided'
          }
          ANTHROPIC_API_KEY: {
            value: 'user_provided'
          }
          GOOGLE_KEY: {
            value: 'user_provided'
          }
          BEDROCK_AWS_DEFAULT_REGION: {
            value: bedrockModel.properties.region
          }
          BEDROCK_AWS_MODELS: {
            value: bedrockModel.properties.model
          }
          SEARCH: {
            value: 'false'
          }
        }
        volumeMounts: [
          {
            volumeName: 'images'
            mountPath: '/app/client/public/images'
          }
          {
            volumeName: 'uploads'
            mountPath: '/app/uploads'
          }
          {
            volumeName: 'skill'
            mountPath: '/app/skill'
          }
          {
            volumeName: 'data'
            mountPath: '/app/data'
          }
          {
            volumeName: 'mongoCa'
            mountPath: '/etc/ssl/rds/mongodb'
          }
        ]
        ports: {
          http: {
            containerPort: 3080
          }
        }
      }
    }
  }
}

resource adminPanelContainer 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'admin-panel'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: 'client/nginx.conf#L61'
    containers: {
      adminPanel: {
        image: 'registry.librechat.ai/librechat-ai/librechat-admin-panel:latest'
        env: {
          PORT: {
            value: '3000'
          }
          SESSION_SECRET: {
            valueFrom: {
              secretKeyRef: {
                secretName: appSecrets.name
                key: 'adminSessionSecret'
              }
            }
          }
          API_SERVER_URL: {
            value: 'http://${apiContainer.properties.hosts.api}:3080'
          }
          VITE_API_BASE_URL: {
            value: 'http://localhost'
          }
          SESSION_COOKIE_SECURE: {
            value: 'false'
          }
        }
        ports: {
          http: {
            containerPort: 3000
          }
        }
      }
    }
  }
}

resource apiRoute 'Radius.Compute/routes@2025-08-01-preview' = {
  name: 'api-route'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: 'client/nginx.conf#L17'
    kind: 'HTTP'
    hostnames: [
      'localhost'
    ]
    rules: [
      {
        matches: [
          {
            httpPath: '/'
          }
        ]
        destinationContainer: {
          resourceId: apiContainer.id
          containerName: 'api'
          containerPort: 3080
        }
      }
    ]
  }
}

resource adminPanelRoute 'Radius.Compute/routes@2025-08-01-preview' = {
  name: 'admin-panel-route'
  properties: {
    environment: environment
    application: librechatApp.id
    codeReference: 'client/nginx.conf#L56'
    kind: 'HTTP'
    hostnames: [
      'admin.localhost'
    ]
    rules: [
      {
        matches: [
          {
            httpPath: '/'
          }
        ]
        destinationContainer: {
          resourceId: adminPanelContainer.id
          containerName: 'adminPanel'
          containerPort: 3000
        }
      }
    ]
  }
}
