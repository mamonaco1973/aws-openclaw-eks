# aws-openclaw-eks

OpenClaw as a ShinyProxy app on EKS Auto Mode: one private agent pod per AD
user, in the browser. Default model Amazon Ergo 1.0. Two more tiles share the
home folder: Web Pages (Apache, directory listing first) and VS Code.

## Layout

- `bedrock-config.sh`: the model list and the default; the only place to edit
- `apply.sh`, `validate.sh`, `destroy.sh`, `check_env.sh`
- `get_password.sh`: the application URL and every login
- `01-directory`, `02-storage`, `03-images`, `04-eks`, `05-shinyproxy`
- `03-images/openclaw/`: the session image; `common/` is shared with VS Code

## Things to know

- The session image must not keep anything needed under `/home`: EFS is
  mounted over it.
- Chats are SQLite in WAL mode and can't live on EFS. `session-state.py` copies
  them to `~/.local/share/openclaw/state.tar.gz` and restores them.
- OpenClaw refuses to start if restored folders are open to group or others.
- OpenClaw opens its WebSocket without the final slash; `session.js`, added by
  nginx, puts it back.
- `MODELS_B64` is base64 because it passes through YAML and pod settings intact.
- LiteLLM is pinned to the version tested with Ergo. Ergo is text-only; don't
  register it with image input or turn on prompt-cache hints.
- `destroy.sh` must remove ShinyProxy and the sessions before Terraform, or the
  EFS claim never deletes.

## House rules

- Comments are at most 80 characters wide and explain why, not what.
- Every script uses `set -euo pipefail` and is safe to rerun.
- Names carry an `openclaw` marker; the leftover check depends on it.
- No sudo and no AWS credentials in sessions. No personal email addresses.
