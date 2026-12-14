#!/usr/bin/env bash
# The Mac App Store build of MacContestLogger (sandboxed, universal). Needs full Xcode and XcodeGen.
#
#   scripts/appstore.sh app [--version X.Y.Z] [--build N] [--out DIR]
#       An ad-hoc signed sandboxed .app for a local check. It has the real bundle identifier: run a copy only
#       through `scripts/smoke-run.py --sandbox`, never directly.
#   scripts/appstore.sh pkg --profile FILE [--version X.Y.Z] [--build N] [--out DIR]
#       [--app-identity NAME] [--installer-identity NAME]
#       Archives, embeds the Mac App Store provisioning profile, signs with „Apple Distribution" and writes the
#       signed installer package for App Store Connect. Nothing is uploaded. The profile is only read; it is never
#       copied anywhere but into the built app.
#
# The version defaults to the one in packaging/appstore/project.yml (1.0.0, build 1). Every upload needs a new build
# number. See packaging/appstore/README.md.
set -euo pipefail

usage() {
  sed -n '2,15p' "$0" >&2
  exit 2
}

[ $# -ge 1 ] || usage
MODE="$1"; shift
case "$MODE" in app|pkg) ;; *) usage ;; esac

VERSION=""
BUILD=""
PROFILE=""
OUT=build/appstore
APP_IDENTITY=""
INSTALLER_IDENTITY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --version) [ $# -ge 2 ] || usage; VERSION="$2"; shift 2 ;;
    --build) [ $# -ge 2 ] || usage; BUILD="$2"; shift 2 ;;
    --profile) [ $# -ge 2 ] || usage; PROFILE="$2"; shift 2 ;;
    --out) [ $# -ge 2 ] || usage; OUT="$2"; shift 2 ;;
    --app-identity) [ $# -ge 2 ] || usage; APP_IDENTITY="$2"; shift 2 ;;
    --installer-identity) [ $# -ge 2 ] || usage; INSTALLER_IDENTITY="$2"; shift 2 ;;
    *) echo "unknown option: $1" >&2; usage ;;
  esac
done

if [ "$MODE" = pkg ]; then
  [ -n "$PROFILE" ] || { echo "pkg needs --profile FILE (a Mac App Store provisioning profile)" >&2; exit 2; }
  [ -f "$PROFILE" ] || { echo "--profile '$PROFILE': no such file" >&2; exit 2; }
  PROFILE="$(cd "$(dirname "$PROFILE")" && pwd)/$(basename "$PROFILE")"
fi
command -v xcodegen >/dev/null || { echo "xcodegen is missing (brew install xcodegen)" >&2; exit 1; }

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
BUNDLE_ID=cz.ok1xoe.maccontestlogger
PROJECT="$ROOT/packaging/appstore/MacContestLogger.xcodeproj"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
ARCHIVE="$OUT/MacContestLogger.xcarchive"
APP="$OUT/MacContestLogger.app"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mcl-appstore.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# Everything about the profile is checked before the long build.
ENTITLEMENTS="$WORK/app.entitlements"
cp packaging/appstore/MacContestLogger.entitlements "$ENTITLEMENTS"
if [ "$MODE" = pkg ]; then
  security cms -D -i "$PROFILE" > "$WORK/profile.plist"
  read_profile() { /usr/libexec/PlistBuddy -c "Print $1" "$WORK/profile.plist" 2>/dev/null; }
  APP_ID="$(read_profile ':Entitlements:com.apple.application-identifier')" \
    || { echo "the profile has no macOS application identifier (not a Mac profile?)" >&2; exit 1; }
  TEAM="$(read_profile ':Entitlements:com.apple.developer.team-identifier')" \
    || { echo "the profile has no team identifier" >&2; exit 1; }
  if [ "$APP_ID" != "$TEAM.$BUNDLE_ID" ]; then
    echo "the profile is for '$APP_ID', expected '$TEAM.$BUNDLE_ID'" >&2
    exit 1
  fi
  if read_profile ':ProvisionedDevices' >/dev/null || read_profile ':ProvisionsAllDevices' >/dev/null; then
    echo "this is a development or Developer ID profile, a Mac App Store distribution profile is needed" >&2
    exit 1
  fi
  /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $APP_ID" "$ENTITLEMENTS"
  /usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $TEAM" "$ENTITLEMENTS"
  # By SHA-1 hash, not by name: a name with accented letters does not survive the shell reliably.
  find_identity() {
    security find-identity -v | LC_ALL=C sed -n "s/^ *[0-9]*) \([0-9A-F]\{40\}\) \"$1: .*($TEAM)\".*/\1/p" | head -n 1
  }
  [ -n "$APP_IDENTITY" ] || APP_IDENTITY="$(find_identity 'Apple Distribution')"
  [ -n "$INSTALLER_IDENTITY" ] || INSTALLER_IDENTITY="$(find_identity '3rd Party Mac Developer Installer')"
  [ -n "$APP_IDENTITY" ] || { echo "no 'Apple Distribution' identity of team $TEAM in the keychain" >&2; exit 1; }
  [ -n "$INSTALLER_IDENTITY" ] || { echo "no installer identity of team $TEAM in the keychain" >&2; exit 1; }
fi

(cd packaging/appstore && xcodegen generate --quiet)
SETTINGS=(ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO)
[ -z "$VERSION" ] || SETTINGS+=(MARKETING_VERSION="$VERSION")
[ -z "$BUILD" ] || SETTINGS+=(CURRENT_PROJECT_VERSION="$BUILD")
rm -rf "$ARCHIVE" "$APP"
# Unsigned: the signature (and the entitlements) are applied below, the same way for both modes. Fresh DerivedData
# every time: an incremental archive over an earlier one was seen to end „successfully" without the app.
xcodebuild -project "$PROJECT" -scheme MacContestLogger -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$WORK/DerivedData" \
  -archivePath "$ARCHIVE" "${SETTINGS[@]}" archive > "$OUT/xcodebuild.log" 2>&1 \
  || { grep -E 'error:|\*\* ' "$OUT/xcodebuild.log" >&2 || true; echo "xcodebuild failed: $OUT/xcodebuild.log" >&2; exit 1; }

[ -d "$ARCHIVE/Products/Applications/MacContestLogger.app" ] \
  || { echo "xcodebuild did not archive the app, see $OUT/xcodebuild.log" >&2; exit 1; }
ditto "$ARCHIVE/Products/Applications/MacContestLogger.app" "$APP"
# Xcode derives the resource bundle's identifier from the name of the checkout folder; give it a fixed one.
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID.MCLCore.resources" \
  "$APP/Contents/Resources/MacContestLogger_MCLCore.bundle/Contents/Info.plist"
ARCHS="$(lipo -archs "$APP/Contents/MacOS/MacContestLogger")"
[ "$ARCHS" = "x86_64 arm64" ] || { echo "architectures '$ARCHS', expected 'x86_64 arm64'" >&2; exit 1; }
# The resource check runs before the sandbox is signed in: a sandboxed run under the real bundle identifier would
# create or touch the app's own container.
"$APP/Contents/MacOS/MacContestLogger" --self-check
for required in ReferenceData/dxcc-json/cty.dat contest-data/index-v2.txt PrivacyInfo.xcprivacy; do
  [ -e "$APP/Contents/Resources/$required" ] || { echo "missing Contents/Resources/$required" >&2; exit 1; }
done

if [ "$MODE" = app ]; then
  xattr -cr "$APP"
  codesign --force -s - --entitlements "$ENTITLEMENTS" "$APP"
  codesign --verify --strict "$APP"
  echo "sandboxed app (ad hoc): $APP"
  exit 0
fi

cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"
# A downloaded profile carries com.apple.quarantine, which App Store Connect rejects.
xattr -cr "$APP"
# Apple's timestamp server does not always answer at the first request.
signed=0
for attempt in 1 2 3; do
  if codesign --force --timestamp -s "$APP_IDENTITY" --entitlements "$ENTITLEMENTS" "$APP"; then
    signed=1
    break
  fi
  echo "signing failed (attempt $attempt of 3)" >&2
  sleep 15
done
[ "$signed" -eq 1 ] || exit 1
codesign --verify --strict --deep "$APP"
codesign -dv "$APP" 2>&1 | grep -E '^(Identifier|Authority|TeamIdentifier)'

SHORT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
NUMBER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")"
PKG="$OUT/MacContestLogger-$SHORT-$NUMBER.pkg"
rm -f "$PKG"
productbuild --component "$APP" /Applications --sign "$INSTALLER_IDENTITY" "$PKG"
pkgutil --check-signature "$PKG"
echo "installer package: $PKG"
echo "dSYMs: $ARCHIVE/dSYMs"
echo "upload it with Transporter (App Store Connect); this script uploads nothing."
