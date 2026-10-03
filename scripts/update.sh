#!/bin/bash
# Updates Falario from GitHub: pulls the branch, builds it and replaces
# /Applications/Falario.app, then starts the new version.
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
    open /Applications/Falario.app
    echo "Installed $(git rev-parse --short HEAD) from $branch."
}

main "$@"
