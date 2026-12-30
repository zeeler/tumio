#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Resources/Info.plist)
TAG="v${VERSION}"
APP_PATH="dist/Tumio.app"
ZIP_NAME="Tumio-${VERSION}.zip"
ZIP_PATH="dist/${ZIP_NAME}"
CHECKSUM_PATH="${ZIP_PATH}.sha256"

echo "Preparing Tumio ${VERSION} (build ${BUILD})"

if [ -n "$(git status --porcelain)" ]; then
    echo "error: working tree is not clean; commit and push changes first." >&2
    exit 1
fi
if [ "$(git branch --show-current)" != "main" ]; then
    echo "error: releases must be created from main." >&2
    exit 1
fi
git fetch origin main --quiet
if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then
    echo "error: HEAD must match origin/main; push the release commit first." >&2
    exit 1
fi
if git rev-parse --verify --quiet "refs/tags/${TAG}" >/dev/null; then
    echo "error: local tag ${TAG} already exists." >&2
    exit 1
fi
if git ls-remote --exit-code --tags origin "refs/tags/${TAG}" >/dev/null 2>&1; then
    echo "error: remote tag ${TAG} already exists." >&2
    exit 1
fi
if ! command -v gh >/dev/null 2>&1; then
    echo "error: GitHub CLI (gh) is not installed." >&2
    exit 1
fi
if ! gh auth status >/dev/null 2>&1; then
    echo "error: GitHub CLI is not logged in. Run 'gh auth login' first." >&2
    exit 1
fi

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
./scripts/build_app.sh

APP_VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${APP_PATH}/Contents/Info.plist")
if [ "${APP_VERSION}" != "${VERSION}" ]; then
    echo "error: built app version ${APP_VERSION} does not match Info.plist ${VERSION}." >&2
    exit 1
fi
codesign --verify --deep --strict "${APP_PATH}"

rm -f "${ZIP_PATH}" "${CHECKSUM_PATH}"
ditto -c -k --keepParent "${APP_PATH}" "${ZIP_PATH}"
(
    cd dist
    shasum -a 256 "${ZIP_NAME}" > "${ZIP_NAME}.sha256"
)

git tag -a "${TAG}" -m "Tumio ${TAG}"
git push origin "${TAG}"

NOTES_ARGS=()
if [ -n "${RELEASE_NOTES_FILE:-}" ]; then
    if [ ! -f "${RELEASE_NOTES_FILE}" ]; then
        echo "error: RELEASE_NOTES_FILE does not exist: ${RELEASE_NOTES_FILE}" >&2
        exit 1
    fi
    NOTES_ARGS=(--notes-file "${RELEASE_NOTES_FILE}")
else
    NOTES_ARGS=(--notes "Tumio ${TAG}")
fi

gh release create "${TAG}" "${ZIP_PATH}" "${CHECKSUM_PATH}" \
    --title "Tumio ${TAG}" \
    --verify-tag \
    --latest \
    "${NOTES_ARGS[@]}"

echo "Release ${TAG} published:"
gh release view "${TAG}" --json url --jq .url
