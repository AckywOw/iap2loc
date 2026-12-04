#!/usr/bin/env bash
# Regenerates ios/iap2loc.xcodeproj from ios/project.yml.
#
# The project file is not committed: project.yml is the single source of truth, which keeps the
# generated pbxproj out of every merge. XcodeGen is the only build-time tool the iOS app needs
# beyond Xcode itself.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root/ios"

if ! command -v xcodegen >/dev/null 2>&1; then
    cat >&2 <<'EOF'
xcodegen is not installed.

  brew install xcodegen

EOF
    exit 1
fi

xcodegen generate

echo "ios/iap2loc.xcodeproj generated. Open it with: open ios/iap2loc.xcodeproj"
