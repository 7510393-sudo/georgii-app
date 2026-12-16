#!/bin/bash
# Проект Xcode из project.yml и библиотека Google ML Kit (P1366).
# После него собирать Chronotheca.xcworkspace, не .xcodeproj.
set -euo pipefail
cd "$(dirname "$0")"
xcodegen generate
command -v pod >/dev/null || brew install cocoapods
pod install
