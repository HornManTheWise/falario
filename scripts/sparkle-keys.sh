#!/bin/bash
# Run once on the Mac: creates the key pair that signs Falario's updates.
# The private key stays in the login keychain and goes into the GitHub secret
# SPARKLE_PRIVATE_KEY; the public key is printed (and copied), for
# SUPublicEDKey in project.yml and Falario-Info.plist. Running it again shows
# the same key. Keep the keychain: without the key, installed copies cannot
# be updated any more.
set -euo pipefail

cd "$(dirname "$0")/.."
repo="HornManTheWise/falario"
tools="build/SourcePackages/artifacts/sparkle/Sparkle/bin"

if [ ! -x "$tools/generate_keys" ]; then
    echo "==> Fetching Sparkle"
    xcodegen generate --quiet
    xcodebuild -quiet -resolvePackageDependencies -project Falario.xcodeproj \
        -scheme Falario -derivedDataPath build
fi

"$tools/generate_keys" --account falario >/dev/null
public=$("$tools/generate_keys" --account falario -p)

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"$tools/generate_keys" --account falario -x "$tmp/key"

if command -v gh >/dev/null && gh secret set SPARKLE_PRIVATE_KEY -R "$repo" < "$tmp/key"; then
    echo "==> Private key saved as the GitHub secret SPARKLE_PRIVATE_KEY."
else
    pbcopy < "$tmp/key"
    open "https://github.com/$repo/settings/secrets/actions/new"
    echo "The private key is on the clipboard. In the browser: Name SPARKLE_PRIVATE_KEY,"
    echo "paste into Secret, click Add secret."
    read -r -p "Press Return when it is saved. "
fi

printf '%s' "$public" | pbcopy
echo
echo "Public key (on the clipboard, not secret): $public"
