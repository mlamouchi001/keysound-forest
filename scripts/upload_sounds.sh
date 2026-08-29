#!/usr/bin/env bash
# Uploads every .ogg in src/sound/ to Roblox via the Open Cloud Assets API and
# regenerates src/shared/SoundIds.luau with the resulting asset ids.
#
# Setup (once):
#   1. https://create.roblox.com/dashboard/credentials → Create API Key
#      - Access permissions: "Assets" → Read + Write
#      - IP restriction: 0.0.0.0/0 (or your IP)
#   2. Run:
#        ROBLOX_API_KEY=xxxx CREATOR_USER_ID=123456 ./scripts/upload_sounds.sh
#      (use CREATOR_GROUP_ID=... instead if the game belongs to a group)
#
# Safe to re-run: sounds already present in SoundIds.luau (id ~= 0) are skipped.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${ROBLOX_API_KEY:?Set ROBLOX_API_KEY (create.roblox.com/dashboard/credentials)}"
if [[ -z "${CREATOR_USER_ID:-}" && -z "${CREATOR_GROUP_ID:-}" ]]; then
    echo "Set CREATOR_USER_ID=<your user id> or CREATOR_GROUP_ID=<group id>" >&2
    exit 1
fi

if [[ -n "${CREATOR_GROUP_ID:-}" ]]; then
    CREATOR_JSON="{\"groupId\":\"${CREATOR_GROUP_ID}\"}"
else
    CREATOR_JSON="{\"userId\":\"${CREATOR_USER_ID}\"}"
fi

IDS_FILE="src/shared/SoundIds.luau"
MAPPING_FILE="$(mktemp)"

# Seed the mapping with any ids already uploaded (skip re-uploads)
/usr/bin/python3 - "$IDS_FILE" > "$MAPPING_FILE" <<'PY'
import re, sys
text = open(sys.argv[1]).read()
for name, value in re.findall(r"(\w+) = (\d+),", text):
    if value != "0":
        print(f"{name}={value}")
PY

for file in src/sound/*.ogg; do
    base="$(basename "$file" .ogg)"
    key="${base%_ALT}"

    if grep -q "^${key}=" "$MAPPING_FILE"; then
        echo "= ${key}: already uploaded, skipping"
        continue
    fi

    echo "> uploading ${key} (${file})…"
    request="{\"assetType\":\"Audio\",\"displayName\":\"${key}\",\"description\":\"Keysound Forest key sound\",\"creationContext\":{\"creator\":${CREATOR_JSON}}}"
    response="$(curl -sS -X POST "https://apis.roblox.com/assets/v1/assets" \
        -H "x-api-key: ${ROBLOX_API_KEY}" \
        -F "request=${request};type=application/json" \
        -F "fileContent=@${file};type=audio/ogg")"

    operation="$(/usr/bin/python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d.get("path") or d.get("operationId") or "")' "$response")"
    if [[ -z "$operation" ]]; then
        echo "!! upload failed for ${key}: ${response}" >&2
        continue
    fi

    asset_id=""
    for _ in $(seq 1 30); do
        sleep 2
        poll="$(curl -sS "https://apis.roblox.com/assets/v1/${operation}" -H "x-api-key: ${ROBLOX_API_KEY}")"
        asset_id="$(/usr/bin/python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print((d.get("response") or {}).get("assetId") or "")' "$poll")"
        if [[ -n "$asset_id" ]]; then
            break
        fi
    done

    if [[ -z "$asset_id" ]]; then
        echo "!! timed out waiting for ${key} (operation ${operation})" >&2
        continue
    fi
    echo "  -> ${key} = ${asset_id}"
    echo "${key}=${asset_id}" >> "$MAPPING_FILE"
done

# Regenerate SoundIds.luau (every catalog key, uploaded ids filled in)
/usr/bin/python3 - "$MAPPING_FILE" "$IDS_FILE" <<'PY'
import re, sys
mapping = {}
for line in open(sys.argv[1]):
    line = line.strip()
    if "=" in line:
        name, value = line.split("=", 1)
        mapping[name] = value
text = open(sys.argv[2]).read()
def repl(match):
    name = match.group(1)
    return f"{name} = {mapping.get(name, match.group(2))},"
text = re.sub(r"(\w+) = (\d+),", repl, text)
open(sys.argv[2], "w").write(text)
print(f"SoundIds.luau updated ({sum(1 for v in mapping.values() if v != '0')} ids)")
PY

echo "Done. Rebuild the place: rojo build -o build/KeysoundForest.rbxl"
