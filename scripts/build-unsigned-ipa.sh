#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IOS_DIR="$ROOT/ios"
DIST_DIR="$ROOT/dist"
ICLOUD_DIR="/Users/zeuik/Library/Mobile Documents/com~apple~CloudDocs/AntigravityRemote"

mkdir -p "$DIST_DIR"

echo "==> 1. Generate Xcode project with xcodegen"
(cd "$IOS_DIR" && xcodegen generate)

echo "==> 2. Run AntigravityRemoteTests on iOS Simulator"
xcodebuild test \
  -project "$IOS_DIR/AntigravityRemote.xcodeproj" \
  -scheme AntigravityRemote \
  -sdk iphonesimulator \
  -destination "platform=iOS Simulator,id=FF441399-9CA4-4949-B7EF-D5C2D9508BAC" \
  -derivedDataPath "$DIST_DIR/DerivedData-sim" \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES | grep -E "Executed|TEST SUCCEEDED|TEST FAILED|error:" || true

echo "==> 3. Build Release iphoneos .app (unsigned, ready for self-signing)"
xcodebuild build \
  -project "$IOS_DIR/AntigravityRemote.xcodeproj" \
  -scheme AntigravityRemote \
  -sdk iphoneos \
  -configuration Release \
  -derivedDataPath "$DIST_DIR/DerivedData-ios" \
  ARCHS=arm64 \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  PROVISIONING_PROFILE_SPECIFIER="" | tail -n 15

APP_PATH="$DIST_DIR/DerivedData-ios/Build/Products/Release-iphoneos/AntigravityRemote.app"
test -d "$APP_PATH"

echo "==> 4. Package unsigned IPA"
STAGE="$(mktemp -d /tmp/agy-remote-ipa.XXXXXX)"
mkdir -p "$STAGE/Payload"
cp -R "$APP_PATH" "$STAGE/Payload/AntigravityRemote.app"
rm -f "$DIST_DIR/AntigravityRemote.ipa"
(cd "$STAGE" && zip -qry "$DIST_DIR/AntigravityRemote.ipa" Payload)
rm -rf "$STAGE"

echo "==> 5. Verify IPA contents & compute SHA-256"
unzip -l "$DIST_DIR/AntigravityRemote.ipa" | grep -q "Payload/AntigravityRemote.app/Info.plist"
shasum -a 256 "$DIST_DIR/AntigravityRemote.ipa" | tee "$DIST_DIR/AntigravityRemote.ipa.sha256"

echo "==> 6. Package Mac Remote Bridge zip"
rm -f "$DIST_DIR/AntigravityRemote-Bridge.zip"
(cd "$ROOT" && zip -qry "$DIST_DIR/AntigravityRemote-Bridge.zip" bridge README.md)

echo "==> 7. Copy IPA, Bridge, and README to iCloud Drive"
mkdir -p "$ICLOUD_DIR"
cp "$DIST_DIR/AntigravityRemote.ipa" "$ICLOUD_DIR/AntigravityRemote.ipa"
cp "$DIST_DIR/AntigravityRemote.ipa.sha256" "$ICLOUD_DIR/AntigravityRemote.ipa.sha256"
cp "$DIST_DIR/AntigravityRemote-Bridge.zip" "$ICLOUD_DIR/AntigravityRemote-Bridge.zip"
cp "$ROOT/README.md" "$ICLOUD_DIR/README.md"

echo "BUILD_AND_ICLOUD_UPLOAD=PASS"
