# Create Kubernetes namespace for KEDA
resource "kubernetes_namespace" "keda" {
  metadata {
    name = "${var.keda_namespace}-${var.environment}"
    labels = {
      "app.kubernetes.io/name"       = "keda"
      "app.kubernetes.io/managed-by" = "terraform"
      "environment"                  = var.environment
    }
  }
}

# Install KEDA using Helm
# Repository: https://kedacore.github.io/charts
# Chart: keda
resource "helm_release" "keda" {
  name       = var.keda_release_name
  repository = "https://kedacore.github.io/charts"
  chart      = "keda"
  version    = var.keda_chart_version
  namespace  = kubernetes_namespace.keda.metadata[0].name
  timeout    = 120 # 2 minutes

  # Wait for all resources to be ready
  wait = true

  depends_on = [kubernetes_namespace.keda]
}
