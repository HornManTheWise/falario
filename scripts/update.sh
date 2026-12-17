#!/bin/bash
# Updates Falario from GitHub: pulls the branch, builds it and replaces
# /Applications/Falario.app, then starts the new version. It keeps only
# that one copy: the build product is deleted and other copies are listed.
#
#   scripts/update.sh            current branch
#   scripts/update.sh <branch>   switch to <branch> first
set -euo pipefail

# Wrapped in a function so bash reads the whole script before running it;
# git pull may replace this file mid-run.
main() {
    cd "$(dirname "$0")/.."
    branch="${1:-$(git rev-parse --abbrev-ref HEAD)}"
    config="${CONFIGURATION:-Debug}"
    app="build/Build/Products/$config/Falario.app"

    if ! git diff --quiet HEAD --; then
        echo "Local changes in $(pwd); commit or stash them first." >&2
        exit 1
    fi

    echo "==> Fetching $branch"
    git fetch origin
    git checkout "$branch"
    git pull --ff-only origin "$branch"

    echo "==> Building ($config)"
    xcodegen generate --quiet
    xcodebuild -quiet -project Falario.xcodeproj -scheme Falario \
        -configuration "$config" -derivedDataPath build build

    if pgrep -xq Falario; then
        echo "==> Quitting the running Falario"
        osascript -e 'tell application id "net.senncloud.Falario" to quit'
        for _ in $(seq 20); do pgrep -xq Falario || break; sleep 0.5; done
    fi

    echo "==> Installing to /Applications"
    rm -rf /Applications/Falario.app
    cp -R "$app" /Applications/

    # One Falario per Mac: drop the build products (ours and those of Xcode
    # builds in DerivedData), so Spotlight, Open With and the media keys only
    # know /Applications/Falario.app. The next build recreates them.
    lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    for built in build/Build/Products/*/Falario.app \
        "$HOME"/Library/Developer/Xcode/DerivedData/Falario-*/Build/Products/*/Falario.app; do
        [ -d "$built" ] || continue
        "$lsregister" -u "$built" >/dev/null 2>&1 || true
        rm -rf "$built"
    done

    # Point out other copies (old downloads, a mounted DMG, the Trash, an
    # app from before the rename to Falario).
    others=""
    while IFS= read -r copy; do
        [ -n "$copy" ] && [ -e "$copy" ] || continue
        [ "$copy" = /Applications/Falario.app ] && continue
        others="$others    $copy"$'\n'
    done < <(mdfind "kMDItemCFBundleIdentifier == 'net.senncloud.Falario' || kMDItemFSName == 'PDF Read Aloud*.app'" 2>/dev/null || true)
    if [ -n "$others" ]; then
        echo "Other copies of Falario on this Mac; remove them so only /Applications/Falario.app is left:"
        printf '%s' "$others"
    fi

    open /Applications/Falario.app
    echo "Installed $(git rev-parse --short HEAD) from $branch."
}

main "$@"
