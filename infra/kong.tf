provider "helm" {
  kubernetes {
    config_path = kind_cluster.lab.kubeconfig_path
  }
}

resource "helm_release" "kong" {
  name             = "kong"
  repository       = "https://charts.konghq.com"
  chart            = "kong"
  namespace        = "kong"
  create_namespace = true

  values = [file("${path.module}/kong-values.yaml")]

  wait    = true
  timeout = 600

  depends_on = [helm_release.monitoring]
}
