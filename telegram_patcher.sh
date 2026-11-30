#!/usr/bin/env bash
set -Eeuo pipefail

export JAVA_TOOL_OPTIONS="${JAVA_TOOL_OPTIONS:--Xms512m -Xmx5g}"

APK="Telegram.apk"
DECOMPILE="Decompile"
OUTPUT="rebuilt_unsigned.apk"

log() {
    printf '\n[%s] %s\n' "$(date '+%H:%M:%S')" "$*"
}

die() {
    echo
    echo "ERROR: $*" >&2
    exit 1
}

require_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "Command not found: $1"
}

log "=== TOOLCHAIN ==="

require_cmd java
require_cmd apktool
require_cmd keytool

java -version 2>&1 | head -n 3
echo
apktool --version
echo
echo "apktool path : $(command -v apktool)"
echo "apktool real : $(readlink -f "$(command -v apktool)" 2>/dev/null || true)"

log "=== APK ==="

if [[ ! -f "$APK" ]]; then
    log "Downloading Telegram APK..."

    python3 - <<'PY'
import urllib.request

url = "https://telegram.org/dl/android/apk"
out = "Telegram.apk"

req = urllib.request.Request(
    url,
    headers={"User-Agent": "Mozilla/5.0"}
)

with urllib.request.urlopen(req, timeout=120) as r:
    with open(out, "wb") as f:
        while True:
            chunk = r.read(1024 * 1024)
            if not chunk:
                break
            f.write(chunk)

print(f"Downloaded: {out}")
PY
fi

[[ -s "$APK" ]] || die "$APK is empty"

ls -lh "$APK"

log "=== CERTIFICATE ==="

keytool -printcert -jarfile "$APK" 2>&1 || true

log "=== CLEAN WORKSPACE ==="

rm -rf "$DECOMPILE"

log "=== DECOMPILE ==="

apktool d \
    -f \
    -r \
    "$APK" \
    -o "$DECOMPILE"

[[ -d "$DECOMPILE" ]] || die "Decompile directory was not created"

log "=== STRUCTURE ==="

echo
echo "DEX:"
find "$DECOMPILE" \
    -maxdepth 1 \
    -type d \
    -name 'smali*' \
    -print \
    | sort

echo
echo "SMALI COUNT:"
find "$DECOMPILE" \
    -type f \
    -name '*.smali' \
    | wc -l

echo
echo "ANDROIDUTILITIES:"
find "$DECOMPILE" \
    -type f \
    -name '*AndroidUtilities*.smali' \
    -print \
    | head -50

echo
echo "USERCONFIG:"
find "$DECOMPILE" \
    -type f \
    -name '*UserConfig*.smali' \
    -print \
    | head -50

log "=== TEST BUILD ==="

rm -f "$OUTPUT"

set +e

apktool b \
    "$DECOMPILE" \
    -r \
    -o "$OUTPUT"

RC=$?

set -e

if [[ "$RC" -ne 0 ]]; then
    echo
    echo "========================================"
    echo "APKTOOL BUILD FAILED"
    echo "========================================"
    echo "exit code : $RC"
    echo "java      : $(java -version 2>&1 | head -n 1)"
    echo "apktool   : $(apktool --version 2>&1 | head -n 1)"
    echo "heap      : ${JAVA_TOOL_OPTIONS:-<unset>}"
    echo

    echo "Failing smali buckets:"
    find "$DECOMPILE" \
        -maxdepth 1 \
        -type d \
        -name 'smali*' \
        -print \
        | sort

    exit "$RC"
fi

[[ -s "$OUTPUT" ]] || die "Build reported success but output APK is missing"

log "=== BUILD SUCCESS ==="

ls -lh "$OUTPUT"

sha256sum "$APK" "$OUTPUT"