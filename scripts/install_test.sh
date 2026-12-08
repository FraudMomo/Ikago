#!/bin/zsh
# Build Ikago Test and install it as /Applications/Ikago Test.app, beside the installed Ikago, which is never touched.
# It has its own app ID and data (tabs, history, passwords, site data, Keychain key), so it starts empty and both can be
# open at once. It never updates itself: run this again.
set -euo pipefail
cd "$(dirname "$0")/.."
target='/Applications/Ikago Test.app'
if pgrep -f "^$target/Contents/MacOS/Ikago" >/dev/null; then
    print -u2 'Ikago Test is open. Quit it, then run this again.'
    exit 1
fi
IKAGO_TEST_BUILD=1 python3 scripts/build.py --flavor release --jobs "${IKAGO_BUILD_JOBS:-4}"
built=build/Ikago.app
# Developer ID, so macOS locks its data to it (ProtectedStorage) and its Keychain key never asks again after a rebuild.
signature="$(codesign -dv --verbose=2 "$built" 2>&1)"
[[ "$signature" == *'Authority=Developer ID Application'* ]] || {
    print -u2 'Ikago Test needs the Developer ID certificate to protect its data; installation stopped.'
    exit 1
}
staging="$(mktemp -d /Applications/.ikago-test.XXXXXX)"
trap 'rm -rf "$staging"' EXIT
/usr/bin/ditto "$built" "$staging/Ikago Test.app"
[[ ! -d "$target" ]] || /usr/bin/trash "$target"
mv "$staging/Ikago Test.app" "$target"
# ditto keeps the build folder's old date, and macOS shows the cached icon until the bundle's date changes.
touch "$target"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$target"
print "Installed $target. It has its own data and can be open beside Ikago."
