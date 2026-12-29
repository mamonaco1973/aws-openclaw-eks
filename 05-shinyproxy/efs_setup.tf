# ==============================================================================
# efs_setup.tf - folders and sample data on the shared file system
# ------------------------------------------------------------------------------
# A new EFS file system is one empty folder owned by root. This job makes the
# layout the sessions expect, once, before ShinyProxy starts:
#   /efs/home   home folders, each private to its user
#   /efs/data   shared by the team, with the sample sales data
# ==============================================================================

locals {
  sales_csv = file("${path.module}/sample-data/sales.csv")
}

resource "kubernetes_config_map_v1" "sample_data" {
  metadata {
    name      = "sample-data"
    namespace = kubernetes_namespace_v1.shinyproxy.metadata[0].name
  }

  data = { "sales.csv" = local.sales_csv }
}

resource "kubernetes_job_v1" "efs_setup" {
  metadata {
    # Jobs can't be changed, so new data means a new job.
    name      = "efs-setup-${substr(sha256(local.sales_csv), 0, 8)}"
    namespace = kubernetes_namespace_v1.shinyproxy.metadata[0].name
  }

  spec {
    backoff_limit = 4

    template {
      metadata {}

      spec {
        restart_policy                  = "OnFailure"
        automount_service_account_token = false

        node_selector = {
          "kubernetes.io/arch" = "amd64"
        }

        container {
          name = "setup"
          # Any image with a shell would do; this one is needed anyway.
          image = local.litellm_image

          security_context {
            run_as_user = 0
          }

          # 10001 is every user's primary group (users.json.template).
          command = ["bash", "-ec", <<-EOT
            install -d -m 0755 /efs/home
            install -d -m 2775 -g 10001 /efs/data
            install -m 0664 -g 10001 /sample/sales.csv /efs/data/sales.csv
            ls -la /efs /efs/data
          EOT
          ]

          volume_mount {
            name       = "efs"
            mount_path = "/efs"
          }

          volume_mount {
            name       = "sample"
            mount_path = "/sample"
          }
        }

        volume {
          name = "efs"
          persistent_volume_claim {
            claim_name = kubernetes_persistent_volume_claim_v1.efs.metadata[0].name
          }
        }

        volume {
          name = "sample"
          config_map {
            name = kubernetes_config_map_v1.sample_data.metadata[0].name
          }
        }
      }
    }
  }

  wait_for_completion = true

  timeouts {
    create = "15m"
  }
}
