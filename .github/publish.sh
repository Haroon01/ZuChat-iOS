#!/bin/bash
# Attaches everything in out/ to the pre-release with the given name
gh release delete "$1" --yes --cleanup-tag || true
case "$1" in
    # The first section of the changelog, without its heading
    *-ipa) title="ZuChat"; notes=$(awk '/^## /{n++; next} n==1' docs/changelog.md) ;;
    *) title="ZuChat test pictures"; notes="Pictures and logs of the automatic tests." ;;
esac
create() { gh release create "$1" out/* --prerelease --title "$title" --notes "$notes" "${@:2}"; }
# GitHub refuses the tag when a newer push changed the workflow; then it goes on the default branch
create "$1" --target "$GITHUB_SHA" || { gh release delete "$1" --yes --cleanup-tag || true; create "$1"; }
