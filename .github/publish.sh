#!/bin/bash
# Attaches everything in out/ to the pre-release with the given name
gh release delete "$1" --yes --cleanup-tag || true
gh release create "$1" out/* --prerelease --target "$GITHUB_SHA" --title "$1" --notes "Built from $GITHUB_SHA. ZuChat.ipa is unsigned, for SideStore."
