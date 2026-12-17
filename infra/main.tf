terraform {
  required_providers {
    kind = {
      source  = "tehcyx/kind"
      version = ">= 0.4"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.17"
    }
  }
}

provider "kind" {}

resource "kind_cluster" "lab" {
  name           = "kong-lab"
  wait_for_ready = true

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"

    node {
      role = "control-plane"

      extra_port_mappings {
        container_port = 30080
        host_port      = 8000
      }
    }

    node {
      role = "worker"
    }

    node {
      role = "worker"
    }
  }
}
