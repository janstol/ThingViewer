#!/usr/bin/env bash
# Archives the iOS app and uploads it to App Store Connect (TestFlight).
#
#   mise run release:ios                        # archive + upload
#   mise run release:ios -- --no-upload         # archive + local IPA only, to check signing
#
# The version and build number come from pubspec.yaml and are shared with Android. Run `mise run bump:build` (which commits the new number) before uploading again, since the stores accept each number only once.
#
# A successful upload tags the commit ios-v<version>-<build> (local only). Tags starting with "v" trigger the Android release, so never use those here.
#
# Uploads authenticate with an App Store Connect API key, taken from:
#   ASC_KEY_ID      the key ID (the key needs the Admin role for cloud signing)
#   ASC_ISSUER_ID   the issuer ID
#   ASC_KEY_PATH    the .p8 file, default ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8
# Set them in your shell or in mise.local.toml (git-ignored) under [env]. --no-upload uses the account signed in to Xcode instead.

set -euo pipefail

cd "$(dirname "$0")/.."

fail() {
  echo "release: $*" >&2
  exit 1
}

upload=true
for arg in "$@"; do
  case "$arg" in
    --no-upload) upload=false ;;
    *) fail "unknown option: $arg" ;;
  esac
done

pubspec_version="$(sed -nE 's/^version: ([0-9.]+\+[0-9]+).*/\1/p' pubspec.yaml)"
[[ -n "$pubspec_version" ]] || fail "could not read the version from pubspec.yaml"
version="${pubspec_version%+*}"
build_number="${pubspec_version#*+}"
tag="ios-v$version-$build_number"

auth=()
if $upload; then
  [[ -z "$(git status --porcelain)" ]] || fail "working tree is not clean, commit or stash first"
  ! git rev-parse -q --verify "refs/tags/$tag" >/dev/null || fail "$tag was already uploaded, run: mise run bump:build"
  [[ -n "${ASC_KEY_ID:-}" ]] || fail "ASC_KEY_ID is not set (see the header of tool/ios_release.sh)"
  [[ -n "${ASC_ISSUER_ID:-}" ]] || fail "ASC_ISSUER_ID is not set"
  key_path="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
  [[ -f "$key_path" ]] || fail "API key file not found: $key_path"
  auth=(-authenticationKeyPath "$key_path" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi

# A dry run gets its own folder, so it never replaces the archive and symbols of an uploaded build.
out="$PWD/build/ios-release/$version-$build_number"
$upload || out="$out-local"
archive="$out/Runner.xcarchive"
commit="$(git rev-parse HEAD)"

echo "Building ThingViewer $version ($build_number) from $(git rev-parse --short HEAD)"
rm -rf "$out"
mkdir -p "$out"

flutter build ios --release --config-only --build-name "$version" --build-number "$build_number"

xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner -configuration Release \
  -destination "generic/platform=iOS" -archivePath "$archive" -allowProvisioningUpdates \
  ${auth[@]+"${auth[@]}"} -quiet archive

info="$archive/Products/Applications/Runner.app/Info.plist"
built="$(plutil -extract CFBundleIdentifier raw "$info") $(plutil -extract CFBundleShortVersionString raw "$info") $(plutil -extract CFBundleVersion raw "$info")"
[[ "$built" == "dev.stol.thingviewer $version $build_number" ]] || fail "unexpected archive: $built"

# The export options say "upload". For a dry run, export locally instead.
options="$out/ExportOptions.plist"
cp ios/ExportOptions.plist "$options"
$upload || plutil -replace destination -string export "$options"

xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$options" \
  -exportPath "$out/export" -allowProvisioningUpdates ${auth[@]+"${auth[@]}"}

if $upload; then
  git tag -a "$tag" -m "ThingViewer iOS $version ($build_number)" "$commit"
  echo "Uploaded $version ($build_number). It shows up in TestFlight after processing."
  echo "Tagged $tag (local; push with: git push origin $tag)."
else
  echo "Archived and exported $version ($build_number) to $out/export (not uploaded)."
fi
