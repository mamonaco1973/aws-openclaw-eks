# ==============================================================================
# FILE: ecr.tf
# ==============================================================================
#
# Purpose:
#   Create the ECR repositories this project pushes to:
#     - openclaw-vscode-eks  : one container per user's VS Code session
#     - openclaw-web-eks     : one Apache per user, showing their home folder
#     - openclaw-session-eks : one container per user's OpenClaw session
#     - openclaw-shinyproxy-eks : ShinyProxy with this lab's configuration
#     - openclaw-litellm-eks    : the shared model proxy
#
# Design:
#   - Images are built and pushed by apply.sh with the local Docker daemon;
#     Terraform only owns the repositories.
#   - force_delete lets destroy.sh remove a repository that still holds
#     images, which a lab teardown always will.
#
# ==============================================================================

resource "aws_ecr_repository" "vscode_session" {
  name                 = "openclaw-vscode-eks"
  image_tag_mutability = "MUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = false
  }
}

resource "aws_ecr_repository" "web_session" {
  name                 = "openclaw-web-eks"
  image_tag_mutability = "MUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = false
  }
}

resource "aws_ecr_repository" "openclaw_session" {
  name                 = "openclaw-session-eks"
  image_tag_mutability = "MUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = false
  }
}

resource "aws_ecr_repository" "shinyproxy" {
  name                 = "openclaw-shinyproxy-eks"
  image_tag_mutability = "MUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = false
  }
}

resource "aws_ecr_repository" "litellm" {
  name                 = "openclaw-litellm-eks"
  image_tag_mutability = "MUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = false
  }
}

output "vscode_session_repository_url" {
  value = aws_ecr_repository.vscode_session.repository_url
}

output "openclaw_session_repository_url" {
  value = aws_ecr_repository.openclaw_session.repository_url
}

output "shinyproxy_repository_url" {
  value = aws_ecr_repository.shinyproxy.repository_url
}

output "litellm_repository_url" {
  value = aws_ecr_repository.litellm.repository_url
}

output "web_session_repository_url" {
  value = aws_ecr_repository.web_session.repository_url
}
