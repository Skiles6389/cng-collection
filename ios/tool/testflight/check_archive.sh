#!/usr/bin/env bash
set -euo pipefail

archive="${1:?archive path required}"
want_bundle="${2:?bundle id required}"
want_version="${3:?version required}"
want_build="${4:?build number required}"

app="$archive/Products/Applications/CnGCollection.app"
plist="$app/Info.plist"
if [ ! -f "$plist" ]; then
  echo "::error::Info.plist not found at $plist"
  exit 1
fi

failed=0
value() {
  /usr/libexec/PlistBuddy -c "Print :$1" "$plist" 2>/dev/null || true
}
expect() {
  local label="$1" got="$2" want="$3"
  if [ "$got" = "$want" ]; then
    echo "ok   $label: $got"
  else
    echo "::error::$label is '$got', expected '$want'"
    failed=1
  fi
}

expect "bundle id" "$(value CFBundleIdentifier)" "$want_bundle"
expect "version" "$(value CFBundleShortVersionString)" "$want_version"
expect "build" "$(value CFBundleVersion)" "$want_build"
expect "display name" "$(value CFBundleDisplayName)" "CnG Collection"
expect "export compliance" "$(value ITSAppUsesNonExemptEncryption)" "false"

if [ -z "$(value NSCameraUsageDescription)" ]; then
  echo "::error::Missing NSCameraUsageDescription"
  failed=1
else
  echo "ok   NSCameraUsageDescription present"
fi

if [ -z "$(value NSPhotoLibraryUsageDescription)" ]; then
  echo "::error::Missing NSPhotoLibraryUsageDescription"
  failed=1
else
  echo "ok   NSPhotoLibraryUsageDescription present"
fi

if [ -f "$app/Assets.car" ]; then
  echo "ok   Assets.car compiled in"
else
  echo "::error::Assets.car missing from app bundle"
  failed=1
fi

exit "$failed"
