#!/bin/bash
# ==============================================================================
# apply.sh - build the OpenClaw on EKS lab
# ------------------------------------------------------------------------------
#   1. 01-directory   VPC and the mini-AD domain controller
#   2. 02-storage     EFS, for home folders and shared data
#   3. 03-images      ECR, then build and push the five images
#   4. 04-eks         EKS Auto Mode cluster, IAM roles, HTTPS load balancer
#   5. 05-shinyproxy  LiteLLM, ShinyProxy and everything else in the cluster
#
# Safe to rerun. The models come from bedrock-config.sh.
# ==============================================================================

export AWS_DEFAULT_REGION="us-east-1"
set -euo pipefail

cd "$(dirname "$0")"

./check_env.sh

source ./bedrock-config.sh
bedrock_export_tf_vars

# ==============================================================================
# 1 AND 2: DIRECTORY AND STORAGE
# ==============================================================================
for phase in 01-directory 02-storage 03-images; do
  echo "NOTE: Building ${phase}..."
  terraform -chdir="${phase}" init
  terraform -chdir="${phase}" apply -auto-approve
done

# ==============================================================================
# 3: IMAGES
# ==============================================================================
# One tag for all five: a hash of everything that goes into them. Unchanged
# files give the same tag, and a rerun leaves the cluster alone.
# ==============================================================================
cd 03-images

declare -A repo
for name in openclaw_session vscode_session web_session shinyproxy litellm; do
  repo[${name}]=$(terraform output -raw "${name}_repository_url")
done

image_tag=$(find common openclaw vscode web shinyproxy litellm -type f -print0 \
  | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-12)
echo "NOTE: Image tag: ${image_tag}"

registry="${repo[shinyproxy]%%/*}"
aws ecr get-login-password \
  | docker login --username AWS --password-stdin "${registry}"

# build NAME DOCKERFILE CONTEXT
build() {
  echo "NOTE: Building the ${1} image..."
  docker build --platform linux/amd64 -f "$2" \
    -t "${repo[$1]}:${image_tag}" "$3"
  docker push "${repo[$1]}:${image_tag}"
}

build openclaw_session openclaw/Dockerfile   .
build vscode_session   vscode/Dockerfile     .
build web_session      web/Dockerfile        .
build shinyproxy       shinyproxy/Dockerfile shinyproxy
build litellm          litellm/Dockerfile    litellm

cd ..

# ==============================================================================
# 4 AND 5: CLUSTER AND APPS
# ==============================================================================
echo "NOTE: Building 04-eks..."
terraform -chdir=04-eks init
terraform -chdir=04-eks apply -auto-approve

aws eks update-kubeconfig --name openclaw-eks > /dev/null
echo "NOTE: kubectl now points at the openclaw-eks cluster."

echo "NOTE: Building 05-shinyproxy..."
terraform -chdir=05-shinyproxy init
terraform -chdir=05-shinyproxy apply -auto-approve \
  -var "image_tag=${image_tag}"

echo ""
./validate.sh
