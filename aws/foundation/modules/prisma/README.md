# Prisma Cloud Defender Module

Dieses Modul deployt [Prisma Cloud Defender](https://docs.prismacloud.io/en/compute-edition/30/admin-guide/install/deploy-defender/defender-types) (Twistlock) als DaemonSet auf EKS.

## Funktionen

- **Runtime Security**: Echtzeit-Überwachung von Containern und Hosts
- **Vulnerability Scanning**: Automatische Schwachstellen-Erkennung
- **Compliance Monitoring**: Überprüfung von Sicherheitsrichtlinien
- **Admission Control**: Webhook für Pod-Zulassung

## Voraussetzungen

- Prisma Cloud Account mit Compute-Lizenz
- Defender-Zertifikate und Credentials von Prisma Cloud Console
- EKS Cluster mit kubectl-Zugriff

## Verwendung

```hcl
module "prisma" {
  source = "./modules/prisma"

  enable_prisma_defender = true
  namespace              = "twistlock"

  # Credentials (aus SSM Parameter Store oder Secrets Manager)
  service_parameter        = var.prisma_service_parameter
  defender_ca_pem          = var.prisma_defender_ca_pem
  defender_client_cert_pem = var.prisma_defender_client_cert_pem
  defender_client_key_pem  = var.prisma_defender_client_key_pem
  admission_cert_pem       = var.prisma_admission_cert_pem
  admission_key_pem        = var.prisma_admission_key_pem

  # Optional: Image Override
  defender_image = "registry-auth.twistlock.com/tw_xxx/twistlock/defender:defender_34_03_138"
}
```

## Variablen

| Variable | Beschreibung | Default |
|----------|--------------|---------|
| `enable_prisma_defender` | Aktiviert das Deployment | `true` |
| `namespace` | Kubernetes Namespace | `twistlock` |
| `create_namespace` | Namespace automatisch erstellen | `true` |
| `service_parameter` | Prisma Service Parameter (base64) | - |
| `defender_ca_pem` | CA Zertifikat (base64) | - |
| `defender_client_cert_pem` | Client Zertifikat (base64) | - |
| `defender_client_key_pem` | Client Key (base64) | - |
| `admission_cert_pem` | Admission Cert (base64) | - |
| `admission_key_pem` | Admission Key (base64) | - |
| `defender_image` | Container Image | `registry-auth.twistlock.com/...` |
| `ws_address` | WebSocket Adresse | `wss://us-west1.cloud.twistlock.com:443` |

## Outputs

| Output | Beschreibung |
|--------|--------------|
| `namespace` | Namespace Name |
| `daemonset_name` | DaemonSet Name |
| `service_name` | Service Name |
| `service_account_name` | ServiceAccount Name |

## Credentials beschaffen

1. Prisma Cloud Console öffnen
2. **Compute > Manage > Defenders > Deploy > Defenders**
3. Deployment-Methode: **Orchestrator (Kubernetes)**
4. YAML-Manifest herunterladen
5. Base64-Werte aus dem Secret extrahieren

## Troubleshooting

```bash
# Defender Status prüfen
kubectl get pods -n twistlock

# Logs anzeigen
kubectl logs -n twistlock -l app=twistlock-defender

# Secret prüfen
kubectl get secret -n twistlock twistlock-secrets

# Defender connectivity test
kubectl exec -n twistlock -it ds/twistlock-defender-ds -- /defender connectivity
```
