#!/bin/bash
# ==============================================================================
# destroy.sh - tear the OpenClaw on EKS lab down, then check nothing is left
# ==============================================================================

export AWS_DEFAULT_REGION="us-east-1"
set -euo pipefail

cd "$(dirname "$0")"

CLUSTER="openclaw-eks"
NS="openclaw"

source ./bedrock-config.sh
bedrock_export_tf_vars

aws sts get-caller-identity > /dev/null

# ==============================================================================
# SESSIONS AND APPS
# ==============================================================================
# While a pod mounts the EFS claim, Kubernetes won't delete the claim and
# Terraform waits on it forever. So ShinyProxy goes first, then its sessions.
# ==============================================================================
if aws eks describe-cluster --name "${CLUSTER}" > /dev/null 2>&1; then
  echo "NOTE: Stopping ShinyProxy and removing session pods..."
  aws eks update-kubeconfig --name "${CLUSTER}" > /dev/null
  kubectl -n "${NS}" delete deployment shinyproxy \
    --ignore-not-found --wait=true --timeout=180s
  kubectl -n "${NS}" delete pod -l openanalytics.eu/sp-proxied-app=true \
    --ignore-not-found --wait=true --timeout=300s

  echo "NOTE: Destroying 05-shinyproxy..."
  terraform -chdir=05-shinyproxy init
  terraform -chdir=05-shinyproxy destroy -auto-approve
else
  echo "NOTE: Cluster ${CLUSTER} not found; skipping 05-shinyproxy."
fi

# ==============================================================================
# EVERYTHING ELSE
# ==============================================================================
for phase in 04-eks 03-images 02-storage; do
  echo "NOTE: Destroying ${phase}..."
  terraform -chdir="${phase}" init
  terraform -chdir="${phase}" destroy -auto-approve
done

# Without this, Secrets Manager holds each name for days and the next build
# fails on it.
for secret in jsmith edavis rpatel akumar admin; do
  aws secretsmanager delete-secret --force-delete-without-recovery \
    --secret-id "${secret}_ad_credentials_openclaw_eks" > /dev/null || true
done
aws secretsmanager delete-secret --force-delete-without-recovery \
  --secret-id openclaw_eks_ldap_credentials > /dev/null || true

echo "NOTE: Destroying 01-directory..."
terraform -chdir=01-directory init
terraform -chdir=01-directory destroy -auto-approve

# ==============================================================================
# LEFTOVERS
# ==============================================================================
# Asks AWS, not Terraform. Fails if AWS can't be asked: no answer must not
# look like "nothing left".
# ==============================================================================
leftovers() {
  aws ec2 describe-vpcs --filters Name=tag:Name,Values=openclaw-eks-vpc \
    --query 'Vpcs[].VpcId' --output text || return 1
  aws ec2 describe-instances --filters \
    "Name=tag:eks:eks-cluster-name,Values=${CLUSTER}" \
    Name=instance-state-name,Values=pending,running,stopping,stopped \
    --query 'Reservations[].Instances[].InstanceId' --output text || return 1
  aws eks list-clusters --query "clusters[?@=='${CLUSTER}']" \
    --output text || return 1
  aws efs describe-file-systems --query \
    "FileSystems[?Name=='openclaw-eks-efs'].FileSystemId" \
    --output text || return 1
  aws ecr describe-repositories --query \
    "repositories[?starts_with(repositoryName,'openclaw-') && ends_with(repositoryName,'-eks')].repositoryName" \
    --output text || return 1
  aws elbv2 describe-load-balancers --query \
    "LoadBalancers[?LoadBalancerName=='openclaw-eks-alb'].LoadBalancerArn" \
    --output text || return 1
  aws secretsmanager list-secrets --query \
    "SecretList[?ends_with(Name,'_openclaw_eks') || starts_with(Name,'openclaw_eks_')].Name" \
    --output text || return 1
}

echo "NOTE: Checking for anything the lab left behind."
left="could not ask AWS"
for _ in $(seq 1 12); do
  left=$(leftovers | xargs) || left="could not ask AWS"
  [[ -z "${left}" ]] && break
  sleep 15
done

if [[ -n "${left}" ]]; then
  echo "ERROR: Still present: ${left}" >&2
  exit 1
fi
echo "NOTE: Nothing left in AWS. Teardown complete."
