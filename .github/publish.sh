#!/bin/bash
# Attaches everything in out/ to the pre-release with the given name
# Left behind when the tests ran out of time
rm -rf out/tests.xcresult
gh release delete "$1" --yes --cleanup-tag || true
case "$1" in
    # The names hold the date, so the last one is the newest
    *-ipa) title="ZuChat"; notes=$(cat "$(ls changelog/release-*.md | tail -1)") ;;
    *) title="ZuChat test pictures"; notes="Pictures and logs of the automatic tests." ;;
esac
create() { gh release create "$1" out/* --prerelease --title "$title" --notes "$notes" "${@:2}"; }
# GitHub refuses the tag when a newer push changed the workflow; then it goes on the default branch
create "$1" --target "$GITHUB_SHA" || { gh release delete "$1" --yes --cleanup-tag || true; create "$1"; }
