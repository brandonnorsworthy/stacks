#!/usr/bin/env bash
# One-shot model downloader for the comfyui stack.
# Does nothing unless COMFYUI_DOWNLOAD=1. Reads /stack/models.txt, downloads each missing file into
# /data/models/<dest>, checks its SHA-256 against the publisher's hash, and only then moves it into place.
# Files already verified (recorded in /data/state/verified.txt) are skipped, so a second run fetches nothing.
set -euo pipefail

if [[ "${COMFYUI_DOWNLOAD:-0}" != "1" ]]; then
  echo "[models] COMFYUI_DOWNLOAD is not 1: nothing to do."
  exit 0
fi

manifest=/stack/models.txt
models=/data/models
state=/data/state
verified="$state/verified.txt"
skip=" ${COMFYUI_SKIP_GROUPS//,/ } "
mkdir -p "$models" "$state"
touch "$verified"

failed=0
while read -r group sha size dest url; do
  [[ -z "${group:-}" || "$group" == \#* ]] && continue
  if [[ "$skip" == *" $group "* ]]; then
    echo "[models] skip ($group): $dest"
    continue
  fi
  if [[ "$dest" != *.safetensors || "$dest" == *..* ]]; then
    echo "[models] refusing $dest: only .safetensors under models/ are allowed" >&2
    failed=1; continue
  fi
  target="$models/$dest"
  if [[ -f "$target" ]] && grep -qx "$sha  $dest" "$verified"; then
    echo "[models] ok: $dest"
    continue
  fi
  mkdir -p "$(dirname "$target")"
  part="$target.part"
  echo "[models] downloading $dest ($((size / 1000000)) MB)"
  # -C - resumes an interrupted download; --fail stops on HTTP errors instead of saving an error page
  if ! curl --fail --location --retry 5 --retry-delay 10 -C - --silent --show-error -o "$part" "$url"; then
    echo "[models] download failed: $dest" >&2
    failed=1; continue
  fi
  echo "[models] checking SHA-256 of $dest"
  actual=$(sha256sum "$part" | cut -d' ' -f1)
  if [[ "$actual" != "$sha" ]]; then
    echo "[models] HASH MISMATCH for $dest: expected $sha, got $actual; deleting it" >&2
    rm -f "$part"
    failed=1; continue
  fi
  mv -f "$part" "$target"
  grep -v "  $dest\$" "$verified" > "$verified.tmp" || true
  echo "$sha  $dest" >> "$verified.tmp"
  mv -f "$verified.tmp" "$verified"
  echo "[models] verified: $dest"
done < "$manifest"

if [[ $failed -ne 0 ]]; then
  echo "[models] finished with errors" >&2
  exit 1
fi
echo "[models] all files present and verified"
