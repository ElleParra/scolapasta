#!/bin/bash
# Builds Scolapasta and publishes it as a GitHub release, with the .dmg attached.
# Usage:  ./release.sh 1.1
# Needs GitHub's command-line tool, signed in once:  gh auth login
set -euo pipefail
cd "$(dirname "$0")"

REPO="ElleParra/scolapasta"
VERSION="${1:-}"
DMG="$HOME/Desktop/Scolapasta.dmg"

if [ -z "${VERSION}" ]; then
  echo "Usage: ./release.sh 1.1"
  exit 1
fi
TAG="v${VERSION}"

if ! command -v gh >/dev/null 2>&1; then
  echo "GitHub's command-line tool isn't installed. Get it from https://cli.github.com"
  exit 1
fi
if ! gh auth status >/dev/null 2>&1; then
  echo "Not signed in to GitHub yet. Run:  gh auth login"
  exit 1
fi

# The version inside the app must match the release.
APP_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
if [ "${APP_VERSION}" != "${VERSION}" ]; then
  echo "This folder contains Scolapasta ${APP_VERSION}, not ${VERSION}."
  echo "Download the latest code (or ask for the version bump) before releasing ${VERSION}."
  exit 1
fi

if gh release view "${TAG}" --repo "${REPO}" >/dev/null 2>&1; then
  echo "Release ${TAG} already exists: https://github.com/${REPO}/releases/tag/${TAG}"
  exit 1
fi

./build.sh

NOTES="release-notes/${VERSION}.md"
if [ ! -f "${NOTES}" ]; then
  NOTES="$(mktemp)"
  printf 'Scolapasta %s\n\n**Download:** Scolapasta.dmg below, then drag Scolapasta into Applications.\n' "${VERSION}" > "${NOTES}"
fi

echo "Publishing ${TAG} on GitHub..."
gh release create "${TAG}" "${DMG}" \
  --repo "${REPO}" \
  --target main \
  --title "Scolapasta ${VERSION}" \
  --notes-file "${NOTES}" \
  --latest

echo ""
echo "Released: https://github.com/${REPO}/releases/tag/${TAG}"
