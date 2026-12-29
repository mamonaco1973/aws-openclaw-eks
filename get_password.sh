#!/bin/bash
# ==============================================================================
# get_password.sh - print the application URL and the lab logins
# ------------------------------------------------------------------------------
# Usage:
#   ./get_password.sh            print the URL and every user's password
#   ./get_password.sh <user>     print only that user's password
#
# Users:
#   edavis, akumar    the demo users
#   jsmith, rpatel    also see ShinyProxy's admin page; validate.sh signs in
#                     as them and restarts any session they have open
#   admin             AD "Admin" domain admin; cannot use the web page
# ==============================================================================

set -euo pipefail

export AWS_DEFAULT_REGION="us-east-1"
export AWS_REGION="us-east-1"

USERS=(edavis akumar jsmith rpatel admin)

# Otherwise an expired login looks like a lab that isn't there.
if ! aws sts get-caller-identity > /dev/null 2>&1; then
  echo "ERROR: Not signed in to AWS, or the login has expired." >&2
  exit 1
fi

password_for() {
  aws secretsmanager get-secret-value \
    --secret-id "$1_ad_credentials_openclaw_eks" \
    --query SecretString --output text | jq -r .password
}

if [[ $# -eq 0 ]]; then
  host=$(aws elbv2 describe-load-balancers --names openclaw-eks-alb \
    --query 'LoadBalancers[0].DNSName' --output text 2>/dev/null) || host=""
  printf "%-8s %s\n\n" "URL" "${host:+https://}${host:-(not found)}"
  for user in "${USERS[@]}"; do
    printf "%-8s %s\n" "${user}" \
      "$(password_for "${user}" 2>/dev/null || echo '(not found)')"
  done
  exit 0
fi

user="$1"
if [[ " ${USERS[*]} " != *" ${user} "* ]]; then
  echo "ERROR: Unknown user '${user}'. Known users: ${USERS[*]}" >&2
  exit 1
fi

password_for "${user}"
