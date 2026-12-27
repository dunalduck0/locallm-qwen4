#!/usr/bin/env bash
# Download the model weights and the vLLM image named in config.json.
set -euo pipefail
source "$(dirname "$0")/config.sh"

hf download "$MODEL_REPO"
docker pull "$IMAGE"
