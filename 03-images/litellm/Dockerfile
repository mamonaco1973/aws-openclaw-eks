# ==============================================================================
# Dockerfile - LiteLLM Proxy
# ------------------------------------------------------------------------------
# The one place in the cluster with Bedrock access. OpenClaw sessions call it
# like an OpenAI server, so they never hold AWS credentials. The model list is
# mounted from a ConfigMap (05-shinyproxy/litellm.tf).
# ==============================================================================

FROM python:3.13-slim

# Pinned: this version was tested with Amazon Ergo's tool calls.
RUN pip install --no-cache-dir 'litellm[proxy]==1.112.1' boto3 \
 && useradd --system --uid 10001 --create-home litellm

USER 10001
EXPOSE 4000
ENTRYPOINT ["litellm", "--config", "/etc/litellm/config.yaml", "--port", "4000"]
