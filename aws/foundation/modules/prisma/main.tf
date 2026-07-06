# =============================================================================
# Prisma Cloud Defender Module - Main
# =============================================================================
# Deploys Prisma Cloud Defender (Twistlock) as a DaemonSet on EKS.
# This provides runtime security, vulnerability scanning, and compliance.
# =============================================================================

# -----------------------------------------------------------------------------
# Namespace
# -----------------------------------------------------------------------------

resource "kubernetes_namespace" "twistlock" {
  count = var.enable_prisma_defender && var.create_namespace ? 1 : 0

  metadata {
    name = var.namespace

    labels = {
      "app.kubernetes.io/name"       = "twistlock"
      "app.kubernetes.io/component"  = "security"
      "app.kubernetes.io/managed-by" = "opentofu"
    }
  }

  lifecycle {
    ignore_changes = [
      # Dynatrace OneAgent Operator adds this label dynamically
      metadata[0].labels["dynakube.internal.dynatrace.com/instance"],
    ]
  }
}

# -----------------------------------------------------------------------------
# RBAC - ClusterRole for Twistlock
# -----------------------------------------------------------------------------

resource "kubernetes_cluster_role" "twistlock_view" {
  count = var.enable_prisma_defender ? 1 : 0

  metadata {
    name = "twistlock-view"
  }

  rule {
    api_groups = ["rbac.authorization.k8s.io"]
    resources  = ["roles", "rolebindings", "clusterroles", "clusterrolebindings"]
    verbs      = ["list"]
  }
}

resource "kubernetes_cluster_role_binding" "twistlock_view" {
  count = var.enable_prisma_defender ? 1 : 0

  metadata {
    name = "twistlock-view-binding"
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = kubernetes_cluster_role.twistlock_view[0].metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account.twistlock[0].metadata[0].name
    namespace = local.namespace
  }
}

# -----------------------------------------------------------------------------
# Secrets
# -----------------------------------------------------------------------------

resource "kubernetes_secret" "twistlock_secrets" {
  count = var.enable_prisma_defender ? 1 : 0

  metadata {
    name      = "twistlock-secrets"
    namespace = local.namespace
  }

  type = "Opaque"

  data = {
    "service-parameter"       = base64decode(var.service_parameter)
    "defender-ca.pem"         = base64decode(var.defender_ca_pem)
    "defender-client-cert.pem" = base64decode(var.defender_client_cert_pem)
    "defender-client-key.pem"  = base64decode(var.defender_client_key_pem)
    "admission-cert.pem"       = base64decode(var.admission_cert_pem)
    "admission-key.pem"        = base64decode(var.admission_key_pem)
  }

  depends_on = [kubernetes_namespace.twistlock]
}

# -----------------------------------------------------------------------------
# Service Account
# -----------------------------------------------------------------------------

resource "kubernetes_service_account" "twistlock" {
  count = var.enable_prisma_defender ? 1 : 0

  metadata {
    name      = "twistlock-service"
    namespace = local.namespace
  }

  secret {
    name = kubernetes_secret.twistlock_secrets[0].metadata[0].name
  }

  depends_on = [kubernetes_namespace.twistlock]
}

# -----------------------------------------------------------------------------
# DaemonSet - Prisma Defender
# -----------------------------------------------------------------------------

resource "kubernetes_daemonset" "twistlock_defender" {
  count = var.enable_prisma_defender ? 1 : 0

  metadata {
    name      = "twistlock-defender-ds"
    namespace = local.namespace
  }

  spec {
    selector {
      match_labels = {
        app = "twistlock-defender"
      }
    }

    template {
      metadata {
        labels = {
          app = "twistlock-defender"
        }

        annotations = {
          "container.apparmor.security.beta.kubernetes.io/twistlock-defender" = "unconfined"
        }
      }

      spec {
        service_account_name = kubernetes_service_account.twistlock[0].metadata[0].name
        restart_policy       = "Always"
        host_pid             = true
        host_network         = true
        dns_policy           = "ClusterFirstWithHostNet"

        container {
          name  = "twistlock-defender"
          image = var.defender_image

          security_context {
            read_only_root_filesystem = true
            privileged                = false

            capabilities {
              add = [
                "NET_ADMIN",   # Required for process monitoring
                "NET_RAW",     # Required for iptables (CNNF, runtime DNS, WAAS)
                "SYS_ADMIN",   # Required for filesystem monitoring
                "SYS_PTRACE",  # Required for local audit monitoring
                "SYS_CHROOT",  # Required for changing mount namespace using setns
                "MKNOD",       # A capability to create special files using mknod(2)
                "SETFCAP",     # A capability to set file capabilities
                "IPC_LOCK",    # Required for perf events monitoring
              ]
            }
          }

          resources {
            limits = {
              memory = var.defender_memory_limit
              cpu    = var.defender_cpu_limit
            }
            requests = {
              cpu = var.defender_cpu_request
            }
          }

          # Environment Variables
          env {
            name  = "WS_ADDRESS"
            value = var.ws_address
          }

          env {
            name  = "DEFENDER_TYPE"
            value = "cri"
          }

          env {
            name  = "LOG_PROD"
            value = "true"
          }

          env {
            name  = "SYSTEMD_ENABLED"
            value = "false"
          }

          env {
            name  = "DOCKER_CLIENT_ADDRESS"
            value = "/var/run/docker.sock"
          }

          env {
            name  = "DEFENDER_CLUSTER_ID"
            value = var.defender_cluster_id
          }

          env {
            name  = "DEFENDER_CLUSTER_NAME_RESOLVING_METHOD"
            value = "default"
          }

          env {
            name  = "DEFENDER_CLUSTER"
            value = ""
          }

          env {
            name  = "MONITOR_SERVICE_ACCOUNTS"
            value = tostring(var.monitor_service_accounts)
          }

          env {
            name  = "MONITOR_ISTIO"
            value = tostring(var.monitor_istio)
          }

          env {
            name  = "COLLECT_POD_LABELS"
            value = tostring(var.collect_pod_labels)
          }

          env {
            name  = "INSTALL_BUNDLE"
            value = var.install_bundle
          }

          env {
            name  = "HOST_CUSTOM_COMPLIANCE_ENABLED"
            value = tostring(var.host_custom_compliance_enabled)
          }

          env {
            name  = "CLOUD_HOSTNAME_ENABLED"
            value = tostring(var.cloud_hostname_enabled)
          }

          env {
            name  = "FIPS_ENABLED"
            value = tostring(var.fips_enabled)
          }

          env {
            name  = "NFTABLES_ENABLED"
            value = tostring(var.nftables_enabled)
          }

          # Volume Mounts
          volume_mount {
            name       = "data-folder"
            mount_path = "/var/lib/twistlock"
          }

          volume_mount {
            name       = "certificates"
            mount_path = "/var/lib/twistlock/certificates"
          }

          volume_mount {
            name       = "docker-sock-folder"
            mount_path = "/var/run"
          }

          volume_mount {
            name       = "passwd"
            mount_path = "/etc/passwd"
            read_only  = true
          }

          volume_mount {
            name       = "syslog-socket"
            mount_path = "/dev/log"
          }

          volume_mount {
            name       = "cri-data"
            mount_path = "/var/lib/containerd"
          }

          volume_mount {
            name       = "cri-rke2-data"
            mount_path = "/var/lib/rancher/rke2/agent/containerd"
          }

          volume_mount {
            name       = "runc-proxy-sock-folder"
            mount_path = "/run"
          }
        }

        # Volumes
        volume {
          name = "certificates"
          secret {
            secret_name  = kubernetes_secret.twistlock_secrets[0].metadata[0].name
            default_mode = "0400"
          }
        }

        volume {
          name = "syslog-socket"
          host_path {
            path = "/dev/log"
          }
        }

        volume {
          name = "data-folder"
          host_path {
            path = "/var/lib/twistlock"
          }
        }

        volume {
          name = "passwd"
          host_path {
            path = "/etc/passwd"
          }
        }

        volume {
          name = "docker-sock-folder"
          host_path {
            path = "/var/run"
          }
        }

        volume {
          name = "cri-data"
          host_path {
            path = "/var/lib/containerd"
          }
        }

        volume {
          name = "cri-rke2-data"
          host_path {
            path = "/var/lib/rancher/rke2/agent/containerd"
          }
        }

        volume {
          name = "runc-proxy-sock-folder"
          host_path {
            path = "/run"
          }
        }
      }
    }
  }

  depends_on = [
    kubernetes_namespace.twistlock,
    kubernetes_service_account.twistlock,
    kubernetes_secret.twistlock_secrets
  ]
}

# -----------------------------------------------------------------------------
# Service - Admission Controller
# -----------------------------------------------------------------------------

resource "kubernetes_service" "defender" {
  count = var.enable_prisma_defender ? 1 : 0

  metadata {
    name      = "defender"
    namespace = local.namespace

    labels = {
      app = "twistlock-defender"
    }
  }

  spec {
    port {
      port        = 443
      target_port = 9998
    }

    selector = {
      app = "twistlock-defender"
    }
  }

  depends_on = [kubernetes_namespace.twistlock]
}

# -----------------------------------------------------------------------------
# Local Values
# -----------------------------------------------------------------------------

locals {
  namespace = var.create_namespace ? kubernetes_namespace.twistlock[0].metadata[0].name : var.namespace
}
