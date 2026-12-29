# ==============================================================================
# FILE: iam.tf
# ==============================================================================
#
# Purpose:
#   IAM roles for the EKS control plane, its Auto Mode nodes, the EFS CSI
#   controller and the LiteLLM proxy.
#
# Role Map:
#   cluster : EKS itself - and, in Auto Mode, the managed Karpenter, load
#             balancer controller and EBS driver running on its behalf.
#   node    : Every Auto Mode instance. Joins the cluster and pulls images
#             from ECR - nothing else.
#   efs_csi : The EFS CSI controller, through EKS Pod Identity.
#   litellm : The shared model proxy, through EKS Pod Identity. Bedrock only.
#
# Design Notes:
#   - Neither ShinyProxy nor the sessions has an IAM role. ShinyProxy
#     launches sessions through the Kubernetes API (RBAC, phase 05), not an
#     AWS API. A role on the sessions would hand its credentials to every
#     user and every agent; they reach models through LiteLLM instead.
#   - Pods cannot borrow the node role: phase 05's network policy blocks
#     session pods from the instance metadata endpoint.
#
# ==============================================================================

resource "random_id" "iam_suffix" {
  byte_length = 3
}

locals {
  iam_id = "openclaw-${random_id.iam_suffix.hex}"
}


# ==============================================================================
# SECTION: Cluster Role
# ==============================================================================

data "aws_iam_policy_document" "eks_assume" {
  statement {
    # Auto Mode tags the sessions it starts with the cluster name.
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "Service"
      identifiers = ["eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "cluster" {
  name               = "eks-cluster-${local.iam_id}"
  assume_role_policy = data.aws_iam_policy_document.eks_assume.json
}

resource "aws_iam_role_policy_attachment" "cluster" {
  for_each = toset([
    "AmazonEKSClusterPolicy",
    "AmazonEKSComputePolicy",
    "AmazonEKSBlockStoragePolicy",
    "AmazonEKSLoadBalancingPolicy",
    "AmazonEKSNetworkingPolicy",
  ])

  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/${each.key}"
}


# ==============================================================================
# SECTION: Node Role
# ==============================================================================

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# EKS creates the access entry that lets this role join the cluster.
resource "aws_iam_role" "node" {
  name               = "eks-node-${local.iam_id}"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

resource "aws_iam_role_policy_attachment" "node" {
  for_each = toset([
    "AmazonEKSWorkerNodeMinimalPolicy",
    "AmazonEC2ContainerRegistryPullOnly",
  ])

  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/${each.key}"
}


# ==============================================================================
# SECTION: EFS CSI Controller Role
# ==============================================================================

data "aws_iam_policy_document" "pod_identity_assume" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "efs_csi" {
  name               = "efs-csi-${local.iam_id}"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_assume.json
}

resource "aws_iam_role_policy_attachment" "efs_csi" {
  role       = aws_iam_role.efs_csi.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEFSCSIDriverPolicy"
}


# ==============================================================================
# SECTION: LiteLLM Role
# ==============================================================================

resource "aws_iam_role" "litellm" {
  name               = "litellm-${local.iam_id}"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_assume.json
}

# A us. inference profile also needs the foundation model behind it, in every
# region the profile can route to.
resource "aws_iam_role_policy" "litellm" {
  name = "bedrock-invoke"
  role = aws_iam_role.litellm.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "bedrock:InvokeModel",
        "bedrock:InvokeModelWithResponseStream",
      ]
      Resource = [
        "arn:aws:bedrock:*::foundation-model/*",
        "arn:aws:bedrock:*:*:inference-profile/*",
      ]
    }]
  })
}

# Phase 05 creates this service account and runs LiteLLM under it.
resource "aws_eks_pod_identity_association" "litellm" {
  cluster_name    = aws_eks_cluster.shinyproxy.name
  namespace       = "openclaw"
  service_account = "litellm"
  role_arn        = aws_iam_role.litellm.arn
}
