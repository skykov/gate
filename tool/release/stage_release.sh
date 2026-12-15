#!/usr/bin/env bash
# Download the released artefacts onto the origin host.
#   bash stage_release.sh 1.0.30 49658645017
set -euo pipefail
VERSION="${1:?version}"
RUN="${2:?run id}"
STAGE="/tmp/gate-final-${RUN}"
MIRROR="https://github.com/skykov/gate-dist/releases/download/v${VERSION}"

rm -rf "${STAGE}"
mkdir -p "${STAGE}"
cd "${STAGE}"

curl -fsSL -O "${MIRROR}/Gate-${VERSION}-windows-x64.zip"
curl -fsSL -O "${MIRROR}/gate-${VERSION}-android-arm64-v8a.apk"
curl -fsSL -O "${MIRROR}/Gate-Setup-${VERSION}-x64.exe"
curl -fsSL -O "${MIRROR}/latest.json"
curl -fsSL -O "${MIRROR}/notes-${VERSION}.html"

for file in Gate-"${VERSION}"-windows-x64.zip gate-"${VERSION}"-android-arm64-v8a.apk Gate-Setup-"${VERSION}"-x64.exe; do
  sha256sum "${file}" > "${file}.sha256"
done

sha256sum ./* > /tmp/stage-"${VERSION}".txt
cat /tmp/stage-"${VERSION}".txt
