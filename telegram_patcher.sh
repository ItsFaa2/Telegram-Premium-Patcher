#!/usr/bin/env bash
set -Eeuo pipefail

APP_NAME="Telegram"
APK="Telegram.apk"
DECOMPILE_DIR="Decompile"
UNSIGNED_APK="unsigned_tg.apk"

# Adjust according to available RAM.
# 2G is safer on GitHub Codespaces / low-RAM environments.
export JAVA_TOOL_OPTIONS="${JAVA_TOOL_OPTIONS:-} -Xms512m -Xmx5g"

log() {
    printf '%s\n' "$*"
}

die() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

command -v python3 >/dev/null || die "python3 not found"
command -v requests >/dev/null 2>&1 || true
command -v java >/dev/null || die "java not found"
command -v apktool >/dev/null || die "apktool not found"
command -v keytool >/dev/null || die "keytool not found"

download_apk() {
    log "Downloading ${APP_NAME}.apk..."

    python3 - <<'PY'
import requests

url = "https://telegram.org/dl/android/apk"
out = "Telegram.apk"

with requests.get(
    url,
    stream=True,
    timeout=(15, 120),
    headers={
        "User-Agent": "Mozilla/5.0"
    },
) as response:
    response.raise_for_status()

    with open(out, "wb") as f:
        for chunk in response.iter_content(chunk_size=1024 * 1024):
            if chunk:
                f.write(chunk)

print(f"Downloaded: {out}")
PY
}

show_apk_certificate() {
    log ""
    log "=== APK CERTIFICATE ==="

    keytool \
        -printcert \
        -jarfile "$APK" || {
            log "WARNING: keytool certificate inspection failed."
            return 0
        }
}

clean_decompile() {
    if [[ -d "$DECOMPILE_DIR" ]]; then
        log "Removing previous ${DECOMPILE_DIR}/..."
        rm -rf "$DECOMPILE_DIR"
    fi
}

decompile_apk() {
    log ""
    log "=== APKTOOL DECOMPILE ==="

    apktool d \
        -f \
        -r \
        "$APK" \
        -o "$DECOMPILE_DIR"

    log "Decompile completed."
}

inspect_smali() {
    log ""
    log "=== SMALI INSPECTION ==="

    if [[ ! -d "$DECOMPILE_DIR" ]]; then
        die "${DECOMPILE_DIR}/ does not exist."
    fi

    log ""
    log "[AndroidUtilities candidates]"

    find "$DECOMPILE_DIR" \
        -type f \
        -name '*AndroidUtilities*.smali' \
        -print \
        | head -100 || true

    log ""
    log "[UserConfig candidates]"

    find "$DECOMPILE_DIR" \
        -type f \
        -name '*UserConfig*.smali' \
        -print \
        | head -100 || true

    log ""
    log "[All smali directories]"

    find "$DECOMPILE_DIR" \
        -maxdepth 2 \
        -type d \
        -name 'smali*' \
        -print
}

verify_smali_tree() {
    log ""
    log "=== SMALI STATISTICS ==="

    local count

    count="$(
        find "$DECOMPILE_DIR" \
            -type f \
            -name '*.smali' \
            -print \
            | wc -l
    )"

    log "Smali files: $count"

    if [[ "$count" -eq 0 ]]; then
        die "No smali files found."
    fi
}

build_apk() {
    log ""
    log "=== APKTOOL BUILD ==="

    rm -rf "${DECOMPILE_DIR}/build"

    # Do NOT add arbitrary patching here.
    # This stage is only responsible for validating that the
    # decoded APK can be reconstructed.
    apktool b \
        "$DECOMPILE_DIR" \
        -o "$UNSIGNED_APK"

    [[ -s "$UNSIGNED_APK" ]] ||
        die "APK build reported success but output is missing."

    log "Built: $UNSIGNED_APK"
}

show_result() {
    log ""
    log "=== RESULT ==="

    ls -lh \
        "$APK" \
        "$UNSIGNED_APK"

    log ""
    sha256sum \
        "$APK" \
        "$UNSIGNED_APK"
}

main() {
    download_apk
    show_apk_certificate

    clean_decompile
    decompile_apk

    inspect_smali
    verify_smali_tree

    build_apk
    show_result
}

main "$@"