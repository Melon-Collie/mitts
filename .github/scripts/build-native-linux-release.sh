#!/bin/bash
# Builds the Linux template_release native kernels inside the Steam Runtime
# SDK, then holds the result to that runtime's glibc.
#
#   build-native-linux-release.sh        # from anywhere in the repository
#
# The runner's own g++ links against the runner's glibc, which is newer than
# the one on a Steam Deck that has not been updated. SCONS_CACHE, when set, must
# be a path inside the repository: only the repository is mounted.
set -euo pipefail

# Steam Linux Runtime 3 (sniper), the oldest runtime Steam still targets.
SDK_IMAGE="registry.gitlab.steamos.cloud/steamrt/sniper/sdk:latest"
GLIBC_FLOOR="2.31"

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LIBRARY="$REPO_DIR/native/bin/libmitts_native.linux.template_release.x86_64.so"

# SCons is pure Python, so the runner installs it and the SDK's own python3
# runs it: nothing is fetched from inside the container.
SCONS_DIR="$REPO_DIR/native/.scons-sdk"
python3 -m pip install --quiet --upgrade --target "$SCONS_DIR" scons

docker run --rm \
  --user "$(id -u):$(id -g)" \
  -v "$REPO_DIR:$REPO_DIR" \
  -w "$REPO_DIR/native" \
  -e HOME=/tmp \
  -e PYTHONPATH="$SCONS_DIR" \
  -e SCONS_CACHE="${SCONS_CACHE:-}" \
  "$SDK_IMAGE" \
  python3 -m SCons platform=linux arch=x86_64 target=template_release \
    use_static_cpp=yes build_profile=build_profile.json -j"$(nproc)"

bash "$REPO_DIR/.github/scripts/check-glibc-floor.sh" "$GLIBC_FLOOR" "$LIBRARY"
