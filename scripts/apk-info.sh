#!/usr/bin/env bash
# Print the compatibility details of an APK and, when a device is connected,
# check that the APK can actually be installed on it.
#
# Usage: scripts/apk-info.sh [APK] [--require-device]
#   APK               defaults to app/build/outputs/apk/debug/app-debug.apk
#   --require-device  fail if no adb device is connected
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../env.sh
source "$root/env.sh"

apk=""
require_device=0
for arg in "$@"; do
    case "$arg" in
        --require-device) require_device=1 ;;
        -*) echo "error: unknown option: $arg" >&2; exit 2 ;;
        *) apk="$arg" ;;
    esac
done
apk="${apk:-$root/app/build/outputs/apk/debug/app-debug.apk}"

fail=0
verify_log="$(mktemp "${TMPDIR:-/tmp}/androidnative-apksigner.XXXXXX")"
trap 'rm -f "$verify_log"' EXIT
ok()  { printf '  ok    %s\n' "$*"; }
bad() { printf '  FAIL  %s\n' "$*"; fail=1; }

[[ -f "$apk" ]] || { echo "error: APK not found: $apk" >&2; exit 1; }

build_tools="$ANDROID_HOME/build-tools/$BUILD_TOOLS_VERSION"
aapt2="$build_tools/aapt2"
apksigner="$build_tools/apksigner"
zipalign="$build_tools/zipalign"
for tool in "$aapt2" "$apksigner" "$zipalign"; do
    [[ -x "$tool" ]] || { echo "error: missing $tool (run ./bootstrap.sh)" >&2; exit 1; }
done

badging="$("$aapt2" dump badging "$apk")"
version_code="$(sed -n "s/^package:.*versionCode='\([^']*\)'.*/\1/p" <<<"$badging")"
version_name="$(sed -n "s/^package:.*versionName='\([^']*\)'.*/\1/p" <<<"$badging")"
min_sdk="$(sed -n "s/^minSdkVersion:'\([^']*\)'.*/\1/p" <<<"$badging")"
target_sdk="$(sed -n "s/^targetSdkVersion:'\([^']*\)'.*/\1/p" <<<"$badging")"
abis="$(sed -n "s/^native-code: \(.*\)/\1/p" <<<"$badging" | tr -d "'")"

echo "APK:        $apk"
echo "Size:       $(du -h "$apk" | cut -f1)"
echo "version:    ${version_name:-?} (code ${version_code:-?})"
echo "SDK:        min ${min_sdk:-?}, target ${target_sdk:-?}"
echo "ABIs:       ${abis:-none (Java-only APK)}"

# Signature schemes. Android 11+ needs v2 or newer for apps targeting 30+.
if "$apksigner" verify --verbose "$apk" >"$verify_log" 2>&1; then
    schemes=""
    for scheme in v1 v2 v3 v4; do
        if grep -q "Verified using $scheme scheme.*true" "$verify_log"; then
            schemes+="$scheme "
        fi
    done
    echo "Signed:     ${schemes:-none}"
    if ! grep -Eq 'Verified using v[234] scheme.*true' "$verify_log"; then
        bad "APK has no v2+ signature; modern Android refuses to install it"
    fi
else
    bad "APK signature verification failed"
fi

if "$zipalign" -c -P 16 -v 4 "$apk" >/dev/null 2>&1; then
    ok "zip-aligned for 4 KB and 16 KB page sizes"
else
    bad "APK is not correctly zip-aligned"
fi

device_count="$(adb devices 2>/dev/null | awk 'NR > 1 && $2 == "device" { n++ } END { print n + 0 }')"
serial="${ANDROID_SERIAL:-}"
if [[ -z "$serial" ]] && (( device_count == 1 )); then
    serial="$(adb devices 2>/dev/null | awk 'NR > 1 && $2 == "device" { print $1; exit }')"
fi

if (( device_count == 0 )); then
    if (( require_device )); then
        bad "no authorised adb device connected (check 'adb devices')"
    else
        echo "Device:     none connected; skipped device compatibility checks"
    fi
elif [[ -z "$serial" ]]; then
    if (( require_device )); then
        bad "multiple devices connected; set ANDROID_SERIAL (make devices)"
    else
        echo "Device:     multiple connected; set ANDROID_SERIAL to check one"
    fi
else
    device_sdk="$(adb -s "$serial" shell getprop ro.build.version.sdk 2>/dev/null | tr -d '\r')"
    device_abis="$(adb -s "$serial" shell getprop ro.product.cpu.abilist 2>/dev/null | tr -d '\r')"
    if [[ -z "$device_abis" ]]; then
        device_abis="$(adb -s "$serial" shell getprop ro.product.cpu.abi 2>/dev/null | tr -d '\r')"
    fi
    echo "Device:     Android SDK ${device_sdk:-?}, ABIs ${device_abis:-?}"

    # Android 14 needs target >= 23; Android 15 needs target >= 24.
    if [[ "$device_sdk" =~ ^[0-9]+$ ]]; then
        if (( device_sdk < min_sdk )); then
            bad "device API $device_sdk is older than the APK's minSdk $min_sdk"
        fi
        if (( device_sdk >= 34 && target_sdk < 23 )); then
            bad "Android 14+ refuses this APK (targetSdk $target_sdk is below 23)"
        fi
        if (( device_sdk >= 35 && target_sdk < 24 )); then
            bad "Android 15+ refuses this APK (targetSdk $target_sdk is below 24)"
        fi
    fi

    compatible=0
    for abi in $abis; do
        case ",$device_abis," in
            *",$abi,"*) compatible=1 ;;
        esac
    done
    if (( compatible )); then
        ok "the connected device supports at least one ABI in this APK"
    else
        bad "no ABI overlap: APK has '$abis', device has '$device_abis'"
    fi
fi

# A signature mismatch with an already installed copy is the most common
# remaining sideload failure. Check package presence when possible.
if [[ -n "$serial" ]]; then
    package="$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" <<<"$badging")"
    if adb -s "$serial" shell pm path "$package" >/dev/null 2>&1; then
        echo "Note:       $package is already installed; use 'make uninstall' first if the signature differs"
    fi
fi

echo
if (( fail )); then
    echo "apk-info: compatibility problems found" >&2
    exit 1
fi
echo "apk-info: APK looks installable"
