# Create the OPA namespace
resource "kubernetes_namespace" "opa" {
  metadata {
    name = var.opa_namespace

    labels = {
      name        = var.opa_namespace
      environment = var.environment
      managed-by  = "terraform"
    }
  }
}

# Deploy opa-config ConfigMap
resource "kubectl_manifest" "opa_config" {
  yaml_body = templatefile("${path.module}/opa-config/opa-configmap.yaml", {
    namespace       = kubernetes_namespace.opa.metadata[0].name
  })

  depends_on = [kubernetes_namespace.opa]
}

# Deploy opa-deployment
resource "kubectl_manifest" "opa_deployment" {
  yaml_body = templatefile("${path.module}/opa-config/opa-deploy.yaml", {
    namespace = kubernetes_namespace.opa.metadata[0].name
  })

  depends_on = [
    kubernetes_namespace.opa,
    kubectl_manifest.opa_config
  ]
}

# Deploy as a cluster service 
resource "kubectl_manifest" "opa_deployment_cluster_service" {
  yaml_body = templatefile("${path.module}/opa-config/opa-svc.yaml", {
    namespace = kubernetes_namespace.opa.metadata[0].name
  })

  depends_on = [
    kubernetes_namespace.opa,
    kubectl_manifest.opa_config,
    kubectl_manifest.opa_deployment
  ]
}
