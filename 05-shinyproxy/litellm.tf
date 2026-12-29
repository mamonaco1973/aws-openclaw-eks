# ==============================================================================
# litellm.tf - the shared model proxy
# ------------------------------------------------------------------------------
# The only pod that can call Bedrock, and its AWS role allows nothing else.
# Sessions reach it by name with a key that is worth nothing outside this
# cluster.
# ==============================================================================

locals {
  litellm_url = "http://litellm.${local.namespace}.svc.cluster.local:4000"

  litellm_config = yamlencode({
    model_list = [for m in var.models : {
      model_name = m.alias
      litellm_params = {
        model           = "bedrock/${m.model}"
        aws_region_name = var.bedrock_region
      }
    }]
    # OpenClaw sends OpenAI parameters some Bedrock models reject; this trims
    # them instead of failing the request.
    litellm_settings = { drop_params = true }
  })
}

resource "random_password" "litellm_key" {
  length  = 40
  special = false
}

resource "kubernetes_secret_v1" "litellm_key" {
  metadata {
    name      = "litellm-key"
    namespace = kubernetes_namespace_v1.shinyproxy.metadata[0].name
  }

  # LiteLLM insists that its key starts with "sk-".
  data = { key = "sk-${random_password.litellm_key.result}" }
}

resource "kubernetes_config_map_v1" "litellm" {
  metadata {
    name      = "litellm"
    namespace = kubernetes_namespace_v1.shinyproxy.metadata[0].name
  }

  data = { "config.yaml" = local.litellm_config }
}

# Phase 04 ties the Bedrock role to this name.
resource "kubernetes_service_account_v1" "litellm" {
  metadata {
    name      = "litellm"
    namespace = kubernetes_namespace_v1.shinyproxy.metadata[0].name
  }
}

resource "kubernetes_deployment_v1" "litellm" {
  metadata {
    name      = "litellm"
    namespace = kubernetes_namespace_v1.shinyproxy.metadata[0].name
    labels    = local.litellm_labels
  }

  spec {
    replicas = 1

    selector {
      match_labels = local.litellm_labels
    }

    template {
      metadata {
        labels = local.litellm_labels

        annotations = {
          # A new model list restarts LiteLLM, which reads it only at start.
          "openclaw/config-hash"        = sha256(local.litellm_config)
          "karpenter.sh/do-not-disrupt" = "true"
        }
      }

      spec {
        service_account_name = kubernetes_service_account_v1.litellm.metadata[0].name

        node_selector = {
          "kubernetes.io/arch" = "amd64"
        }

        container {
          name  = "litellm"
          image = local.litellm_image

          port {
            container_port = 4000
          }

          env {
            name = "LITELLM_MASTER_KEY"
            value_from {
              secret_key_ref {
                name = kubernetes_secret_v1.litellm_key.metadata[0].name
                key  = "key"
              }
            }
          }

          volume_mount {
            name       = "config"
            mount_path = "/etc/litellm"
            read_only  = true
          }

          resources {
            requests = {
              cpu    = "500m"
              memory = "2Gi"
            }
            limits = {
              memory = "2Gi"
            }
          }

          # Run inside the pod, so the network policy needs no exception.
          readiness_probe {
            exec {
              command = ["python", "-c", join("", [
                "import urllib.request as u;",
                "u.urlopen('http://127.0.0.1:4000/health/liveliness',timeout=4)",
              ])]
            }
            initial_delay_seconds = 10
            period_seconds        = 10
            timeout_seconds       = 8
          }
        }

        volume {
          name = "config"
          config_map {
            name = kubernetes_config_map_v1.litellm.metadata[0].name
          }
        }
      }
    }
  }
}

resource "kubernetes_service_v1" "litellm" {
  metadata {
    name      = "litellm"
    namespace = kubernetes_namespace_v1.shinyproxy.metadata[0].name
  }

  spec {
    selector = local.litellm_labels

    port {
      port        = 4000
      target_port = 4000
    }
  }
}
