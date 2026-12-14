#!/usr/bin/env bash
# scripts/app-build.sh (make app-build): build the console image (arm64). The
# build context is staged to $TMPDIR: macOS TCC can refuse Podman reads under
# ~/Documents, and xattrs (._ files) break the build.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
export COPYFILE_DISABLE=1

prefix=$(vhs_conf VHS_IMAGE_PREFIX)
tag=$(vhs_conf VHS_IMAGE_TAG)
ctx=$(mktemp -d "${TMPDIR:-/tmp}/vhs-ui.XXXXXX")
trap 'rm -rf "$ctx"' EXIT
rsync -a --exclude node_modules --exclude .nuxt --exclude .output --exclude .data --exclude test \
  --exclude '._*' --exclude .DS_Store "$VHS_ROOT/ui/" "$ctx/"
xattr -rc "$ctx" 2>/dev/null || true
# common.sh sets umask 077; the image runs as a non-root user that must read these files.
chmod -R a+rX "$ctx"
echo "app-build: building $prefix/ui:$tag"
podman build -q --format docker --platform linux/arm64 \
  --build-arg NODE_IMAGE="$(vhs_conf NODE_IMAGE)" \
  -t "$prefix/ui:$tag" -f "$ctx/Containerfile" "$ctx" >/dev/null
arch=$(podman image inspect "$prefix/ui:$tag" --format '{{.Architecture}}')
[ "$arch" = arm64 ] || die "app-build: ui is $arch, not arm64"
echo "app-build: $prefix/ui:$tag ($arch)"
