#!/bin/sh
# ui/entrypoint.sh: Nitro serves HTTPS itself when NITRO_SSL_CERT and
# NITRO_SSL_KEY hold the PEMs (D18). Read them from the mounted files, then
# hand over to the server; nothing is printed.
set -eu
NITRO_SSL_CERT="$(cat /tls/vault.crt)"
NITRO_SSL_KEY="$(cat /tls/vault.key)"
export NITRO_SSL_CERT NITRO_SSL_KEY
exec node /app/.output/server/index.mjs
