#!/bin/bash

set -euo pipefail

if [[ $# -ne 1 || ! $1 =~ ^[0-9]+$ ]]; then
    echo "Usage: $0 <build-number>" >&2
    exit 2
fi

script_directory=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repository_root=$(cd "$script_directory/../.." && pwd)
build_number=$1
build_root=${NITRO_TESTFLIGHT_BUILD_ROOT:-"$HOME/Builds/ElementX-TestFlight"}
build_directory="$build_root/$build_number"
archive_path="$build_directory/ElementX.xcarchive"
derived_data_path=${NITRO_TESTFLIGHT_DERIVED_DATA_PATH:-"$HOME/Library/Developer/Xcode/DerivedData/NitroElementXRelease"}
authentication_key_path=${NITRO_ASC_AUTH_KEY_PATH:-"$HOME/.appstoreconnect/private_keys/AuthKey_XNG7V5KX5G.p8"}
authentication_key_id=${NITRO_ASC_AUTH_KEY_ID:-XNG7V5KX5G}
authentication_key_issuer_id=${NITRO_ASC_AUTH_KEY_ISSUER_ID:-69a6de6e-8710-47e3-e053-5b8c7c11a4d1}
signing_keychain=${NITRO_SIGNING_KEYCHAIN:-"$HOME/Library/Keychains/element-nitro-build.keychain-db"}
signing_password_file=${NITRO_SIGNING_PASSWORD_FILE:-"$HOME/.config/element-nitro-release/signing-keychain-password"}
maptiler_api_key_file=${NITRO_MAPTILER_API_KEY_FILE:-"$HOME/.config/element-nitro-release/maptiler-api-key"}
marketing_version=${NITRO_MARKETING_VERSION:-$(sed -n 's/^[[:space:]]*MARKETING_VERSION: //p' "$repository_root/project.yml" | head -1)}
matrix_rust_sdk_directory="$repository_root/../matrix-rust-sdk"
expected_matrix_rust_sdk_revision=$(sed -nE 's/.*matrix-rust-sdk-nitro@([0-9a-f]{40}).*/\1/p' "$repository_root/project.yml" | head -1)

if [[ -e $archive_path ]]; then
    echo "Archive already exists: $archive_path" >&2
    exit 2
fi

xcodegen_version=$(xcodegen --version)
if [[ ! $xcodegen_version =~ ([0-9]+)\.([0-9]+) ]] ||
    (( BASH_REMATCH[1] < 2 || (BASH_REMATCH[1] == 2 && BASH_REMATCH[2] < 48) )); then
    echo "XcodeGen 2.48 or later is required for the upstream JSON project format." >&2
    exit 2
fi

if [[ ! -f $authentication_key_path ]]; then
    echo "App Store Connect authentication key not found: $authentication_key_path" >&2
    exit 2
fi

if [[ ! -s $maptiler_api_key_file ]]; then
    echo "MapTiler API key not found: $maptiler_api_key_file" >&2
    exit 2
fi

if ! git -C "$matrix_rust_sdk_directory" rev-parse --is-inside-work-tree > /dev/null 2>&1; then
    echo "Matrix Rust SDK checkout not found: $matrix_rust_sdk_directory" >&2
    exit 2
fi

if [[ -z $expected_matrix_rust_sdk_revision ]]; then
    echo "Pinned Matrix Rust SDK revision not found in project.yml." >&2
    exit 2
fi

actual_matrix_rust_sdk_revision=$(git -C "$matrix_rust_sdk_directory" rev-parse HEAD)
if [[ $actual_matrix_rust_sdk_revision != "$expected_matrix_rust_sdk_revision" ]]; then
    echo "Matrix Rust SDK revision mismatch." >&2
    echo "Expected: $expected_matrix_rust_sdk_revision" >&2
    echo "Actual:   $actual_matrix_rust_sdk_revision" >&2
    exit 2
fi

# Regenerate the project after merging upstream so the Nitro variant overrides
# cannot be replaced by upstream's checked-in project configuration.
(
    cd "$repository_root"
    xcodegen generate
)
if [[ ! -f $repository_root/ElementX.xcodeproj/project.xcproj ||
      -f $repository_root/ElementX.xcodeproj/project.pbxproj ]]; then
    echo "Expected only project.xcproj after generation; check for an obsolete project.pbxproj." >&2
    exit 2
fi

maptiler_api_key=$(< "$maptiler_api_key_file")
if [[ ! $maptiler_api_key =~ ^[A-Za-z0-9_-]+$ ]]; then
    echo "MapTiler API key contains unexpected characters." >&2
    exit 2
fi

release_configuration_directory=$(mktemp -d "${TMPDIR:-/tmp}/nitro-release.XXXXXX")
info_plist_path="$repository_root/ElementX/SupportingFiles/Info.plist"
info_plist_backup="$release_configuration_directory/Info.plist"
cp "$info_plist_path" "$info_plist_backup"
cleanup() {
    cp "$info_plist_backup" "$info_plist_path"
    rm -rf "$release_configuration_directory"
}
trap cleanup EXIT
/usr/libexec/PlistBuddy -c "Set :nitroMapTilerAPIKey $maptiler_api_key" "$info_plist_path"
unset maptiler_api_key

if [[ -f $signing_keychain && -f $signing_password_file ]]; then
    security unlock-keychain -p "$(< "$signing_password_file")" "$signing_keychain"
fi

mkdir -p "$build_directory" "$derived_data_path"

(
    cd "$matrix_rust_sdk_directory"
    unset SDKROOT
    cargo xtask swift build-framework \
        --release \
        --target=aarch64-apple-ios \
        --ios-deployment-target=18.5
)

cd "$repository_root"

xcodebuild \
    -project ElementX.xcodeproj \
    -scheme ElementX \
    -configuration Release \
    -destination generic/platform=iOS \
    -archivePath "$archive_path" \
    -derivedDataPath "$derived_data_path" \
    MARKETING_VERSION="$marketing_version" \
    CURRENT_PROJECT_VERSION="$build_number" \
    -allowProvisioningUpdates \
    -authenticationKeyPath "$authentication_key_path" \
    -authenticationKeyID "$authentication_key_id" \
    -authenticationKeyIssuerID "$authentication_key_issuer_id" \
    archive 2>&1 | tee "$build_directory/archive.log"
