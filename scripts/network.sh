#!/bin/sh
# scripts/network.sh: create the shared network if it does not exist.
set -eu
podman network exists vhs-internal || podman network create --label io.vhs.project=vault_handshake vhs-internal >/dev/null
