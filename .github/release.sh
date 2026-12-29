#!/bin/bash
# Makes the release with this tag: the app and the newest changelog, nothing else
gh release delete "$1" --yes --cleanup-tag || true
# The names hold the date, so the last one is the newest
notes=$(cat "$(ls changelog/release-*.md | tail -1)")
create() { gh release create "$1" out/ZuChat.ipa --prerelease --title ZuChat --notes "$notes" "${@:2}"; }
# GitHub refuses the tag when a newer push changed the workflow; then it goes on the default branch
create "$1" --target "$GITHUB_SHA" || { gh release delete "$1" --yes --cleanup-tag || true; create "$1"; }
