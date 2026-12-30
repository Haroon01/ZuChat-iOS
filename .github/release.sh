#!/bin/bash
# Releases the app, only for a version that was agreed with the owner.
# The commit message has to say "[release vX.Y]" with the version of the project. Anything else makes no release.
set -euo pipefail
refuse() { echo "No release: $1" >&2; exit 1; }

version=$(sed -n 's/.*MARKETING_VERSION = \([^;]*\);.*/\1/p' ZuChat.xcodeproj/project.pbxproj | sort -u)
[[ "$version" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || refuse "the project has no single version number"
[[ "${MESSAGE:-}" == *"[release v$version]"* ]] || refuse "the message does not say [release v$version]"
tag="v$version"
# A version is released once
[[ -z "$(git ls-remote --tags origin "refs/tags/$tag")" ]] || refuse "$tag is released already"
# The names of the changelogs hold the date, so the last one is the newest
notes=$(ls changelog/release-*.md | tail -1)
grep -qxF "## $tag" "$notes" || refuse "$notes has no line \"## $tag\""

gh release create "$tag" out/ZuChat.ipa --latest --title "ZuChat $tag" --notes-file "$notes" --target "$GITHUB_SHA"
