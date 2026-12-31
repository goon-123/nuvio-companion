#!/bin/bash
# Makes NuvioCompanion.xcodeproj from project.yml with a fixed XcodeGen.
set -euo pipefail
version=2.49.1 sha=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
work=$(mktemp -d)
curl -fsSL --retry 3 -o "$work/xcodegen.zip" "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip"
echo "$sha  $work/xcodegen.zip" | shasum -a 256 -c -
unzip -q "$work/xcodegen.zip" -d "$work"
"$work/xcodegen/bin/xcodegen" generate
