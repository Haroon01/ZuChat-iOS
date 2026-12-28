#!/bin/bash
# Attaches everything in out/ to the pre-release with the given name
gh release delete "$1" --yes --cleanup-tag || true
create() { gh release create "$1" out/* --prerelease --title "$1" --notes "Built from $GITHUB_SHA. ZuChat.ipa is unsigned, for SideStore." "${@:2}"; }
# GitHub refuses the tag when a newer push changed the workflow; then it goes on the default branch
create "$1" --target "$GITHUB_SHA" || { gh release delete "$1" --yes --cleanup-tag || true; create "$1"; }
