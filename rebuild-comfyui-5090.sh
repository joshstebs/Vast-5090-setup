#!/usr/bin/env bash
# rebuild-comfyui-5090.sh
#
# Rebuilds the Vast.ai RTX 5090 ComfyUI box from scratch, or adds Wan 2.2 to it.
# Run as root on a fresh vastai/comfy instance (or on the existing box).
# Safe to re-run: downloads skip files that already exist at the right size.
#
# Usage:
#   bash rebuild-comfyui-5090.sh            # Part 1 only: MiniMax H3 setup
#   bash rebuild-comfyui-5090.sh --wan-only # Part 2 only: delete Ref2VA, install Wan 2.2
#   bash rebuild-comfyui-5090.sh --all      # Part 1 then Part 2 (fresh box end state)
#
# What Part 1 installs (MiniMax H3 FL2VA, ComfyUI 0.46):
#   diffusion model FL2VA int8 pruned, Qwen3-VL 32B NVFP4 text encoder,
#   video + audio VAEs, lightx2v 8-step turbo LoRA, and the three NSFW LoRAs
#   that have a public Hugging Face mirror. Total download about 44.4 GB.
#   Ref2VA is deliberately NOT downloaded: the approved plan deletes it to
#   free 21 GB. Uncomment the optional line in part 1 to restore it.
#
# What Part 2 installs (Wan 2.2 A14B image-to-video, FP8):
#   high + low noise experts, umt5 text encoder, Wan 2.1 VAE (the 14B I2V
#   VAE). Total download about 35.6 GB, after deleting Ref2VA (21 GB freed).
#
# Hugging Face downloads need no login for these public repos.
# Civitai downloads DO need an API token for mature content. See part 1,
# section D: four NSFW LoRAs are Civitai-only. Their version and file IDs
# were resolved from the Civitai API on 2026-11-21. Set CIVITAI_TOKEN in
# the environment before running; the token is never written into this file.
#
# Workflow JSONs (v1, v2, Wan) are copied from this script's own directory
# into ComfyUI user/default/workflows/ when present. Copy them next to the
# script before running it, or scp them to the box separately.
#
# No em dashes in this file, per house style.

set -u
FAILURES=0

# Validate the mode first, before touching the filesystem.
MODE="${1:-}"
case "$MODE" in
  ""|--wan-only|--all) ;;
  *)
    echo "Usage: bash $0 [--wan-only | --all]" >&2
    exit 2
    ;;
esac

log() { echo "[rebuild] $*"; }
warn() { echo "[rebuild] WARNING: $*" >&2; }
fail() { echo "[rebuild] FAILED: $*" >&2; FAILURES=$((FAILURES + 1)); }

for cmd in curl git; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "[rebuild] FAILED: required command missing: $cmd" >&2; exit 1; }
done

# aria2c is strongly preferred for downloads: this host's single-connection
# Hugging Face speed is ~2 MB/s, but 16 parallel connections reach ~200 MB/s.
# Install it when missing; fall back to curl when the install fails.
if ! command -v aria2c >/dev/null 2>&1; then
  if apt-get install -y -qq aria2 >/dev/null 2>&1; then
    log "installed aria2c for parallel downloads"
  else
    warn "aria2c unavailable, downloads will use single-connection curl (slow)"
  fi
fi

# ---------------------------------------------------------------- paths
if [ -d /opt/workspace-internal/ComfyUI ]; then
  COMFY=/opt/workspace-internal/ComfyUI
elif [ -d /workspace/ComfyUI ]; then
  COMFY=/workspace/ComfyUI
else
  echo "[rebuild] FAILED: no ComfyUI directory found (looked in /opt/workspace-internal/ComfyUI and /workspace/ComfyUI)" >&2
  exit 1
fi
MODELS="$COMFY/models"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HF="https://huggingface.co"

if [ -x /venv/main/bin/python ]; then
  PY=/venv/main/bin/python
else
  PY=python3
fi
log "ComfyUI dir: $COMFY"
log "Python: $PY"

mkdir -p "$MODELS/diffusion_models" "$MODELS/text_encoders" "$MODELS/vae" "$MODELS/loras" "$COMFY/user/default/workflows"

# ---------------------------------------------------------------- helpers
# download <url> <dest> <expected_bytes>
# Skips when the file already exists at the expected size (within 1 percent).
# Resumes partial downloads. Retries 3 times.
download() {
  local url="$1" dest="$2" expected="$3"
  if [ -f "$dest" ]; then
    local have
    have=$(stat -c%s "$dest")
    local lo=$((expected - expected / 100))
    local hi=$((expected + expected / 100))
    if [ "$have" -ge "$lo" ] && [ "$have" -le "$hi" ]; then
      log "skip (already there, $have bytes): $(basename "$dest")"
      return 0
    fi
    log "resuming partial file ($have of $expected bytes): $(basename "$dest")"
  fi
  log "downloading $(basename "$dest") (${expected} bytes)..."
  # aria2c first: 16 parallel connections (~200 MB/s here) vs ~2 MB/s for
  # single-connection curl. Falls back to curl when aria2c is absent/fails.
  local ok=0
  if command -v aria2c >/dev/null 2>&1; then
    if aria2c -x 16 -s 16 -k 1M -c --file-allocation=none --allow-overwrite=true -d "$(dirname "$dest")" -o "$(basename "$dest")" "$url" >/dev/null 2>&1; then
      ok=1
    else
      warn "aria2c failed for $(basename "$dest"), falling back to curl"
    fi
  fi
  if [ "$ok" -eq 0 ]; then
    if curl -fL --retry 3 --retry-delay 5 -C - -o "$dest" "$url"; then
      ok=1
    else
      fail "download failed: $url"
      return 1
    fi
  fi
  if [ "$ok" -eq 1 ]; then
    local have
    have=$(stat -c%s "$dest")
    local lo=$((expected - expected / 100))
    local hi=$((expected + expected / 100))
    if [ "$have" -ge "$lo" ] && [ "$have" -le "$hi" ]; then
      log "ok: $(basename "$dest") ($have bytes)"
      return 0
    fi
    fail "size mismatch after download: $(basename "$dest") is $have bytes, expected $expected"
    return 1
  fi
  fail "download failed: $url"
  return 1
}

# download_civitai <url> <dest> <expected_bytes>
# Like download(), but sends the Civitai API token from $CIVITAI_TOKEN
# as a Bearer header. Skips quietly when no token is set. The token
# never appears in the URL, so it stays out of logs.
download_civitai() {
  local url="$1" dest="$2" expected="$3"
  if [ -z "${CIVITAI_TOKEN:-}" ]; then
    log "skip (no CIVITAI_TOKEN set): $(basename "$dest")"
    return 0
  fi
  if [ -f "$dest" ]; then
    local have
    have=$(stat -c%s "$dest")
    local lo=$((expected - expected / 100))
    local hi=$((expected + expected / 100))
    if [ "$have" -ge "$lo" ] && [ "$have" -le "$hi" ]; then
      log "skip (already there, $have bytes): $(basename "$dest")"
      return 0
    fi
    log "resuming partial file ($have of $expected bytes): $(basename "$dest")"
  fi
  log "downloading $(basename "$dest") (${expected} bytes, Civitai)..."
  if curl -fL --retry 3 --retry-delay 5 -C - -H "Authorization: Bearer $CIVITAI_TOKEN" -o "$dest" "$url"; then
    local have
    have=$(stat -c%s "$dest")
    local lo=$((expected - expected / 100))
    local hi=$((expected + expected / 100))
    if [ "$have" -ge "$lo" ] && [ "$have" -le "$hi" ]; then
      log "ok: $(basename "$dest") ($have bytes)"
      return 0
    fi
    fail "size mismatch after download: $(basename "$dest") is $have bytes, expected $expected"
    return 1
  fi
  fail "download failed: $url"
  return 1
}

# verify_file <path> <expected_bytes> : 0 when present at the right size.
verify_file() {
  local path="$1" expected="$2"
  if [ ! -f "$path" ]; then
    fail "missing: $path"
    return 1
  fi
  local have
  have=$(stat -c%s "$path")
  local lo=$((expected - expected / 100))
  local hi=$((expected + expected / 100))
  if [ "$have" -ge "$lo" ] && [ "$have" -le "$hi" ]; then
    log "verified: $path ($have bytes)"
    return 0
  fi
  fail "size mismatch: $path is $have bytes, expected $expected"
  return 1
}

# verify_headers <dir> : parse every safetensors header in a directory.
# Best effort: warns instead of failing when the safetensors package is absent.
verify_headers() {
  local dir="$1"
  "$PY" - "$dir" <<'PYEOF'
import glob, os, sys
try:
    from safetensors import safe_open
except ImportError:
    print("[rebuild] WARNING: safetensors package not importable, header check skipped")
    sys.exit(0)
bad = 0
for path in sorted(glob.glob(os.path.join(sys.argv[1], "*.safetensors"))):
    try:
        with safe_open(path, framework="pt") as f:
            keys = list(f.keys())
        print(f"[rebuild] header ok: {os.path.basename(path)} ({len(keys)} tensors)")
    except Exception as e:
        print(f"[rebuild] FAILED: bad header in {path}: {e}")
        bad += 1
sys.exit(1 if bad else 0)
PYEOF
  if [ "$?" -ne 0 ]; then
    fail "safetensors header check failed in $dir"
  fi
}

check_disk() {
  local need_gb="$1"
  local free_gb
  free_gb=$(df --output=avail -BG "$MODELS" | tail -1 | tr -dc '0-9')
  log "disk free on models volume: ${free_gb} GB (need about ${need_gb} GB)"
  if [ "$free_gb" -lt "$need_gb" ]; then
    warn "free disk (${free_gb} GB) is below the ${need_gb} GB this part downloads; downloads may fail partway"
  fi
}

# ---------------------------------------------------------------- part 1
part1() {
  log "=== Part 1: MiniMax H3 FL2VA setup ==="
  check_disk 45

  log "--- Python deps (torch is already in the image, do not reinstall it) ---"
  "$PY" -c "import torch; print('[rebuild] torch', torch.__version__)" || warn "torch import failed; the image is expected to ship torch 2.10.0+cu128"
  "$PY" -m pip install --upgrade "git+https://github.com/huggingface/diffusers.git" "accelerate==1.16.0" "peft==0.22.0" || fail "pip install of diffusers/accelerate/peft failed"
  "$PY" -c "import diffusers, accelerate, peft; print('[rebuild] diffusers', diffusers.__version__)" || fail "diffusers import check failed"

  log "--- A. H3 base models (Comfy-Org/MiniMax-H3, public, no login) ---"
  download "$HF/Comfy-Org/MiniMax-H3/resolve/main/diffusion_models/minimax_h3_fl2va_pruned_int8_convrot.safetensors" \
    "$MODELS/diffusion_models/minimax_h3_fl2va_pruned_int8_convrot.safetensors" 20970379616
  download "$HF/Comfy-Org/MiniMax-H3/resolve/main/text_encoders/qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors" \
    "$MODELS/text_encoders/qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors" 15687142551
  download "$HF/Comfy-Org/MiniMax-H3/resolve/main/vae/minimax_h3_video_vae_fp16.safetensors" \
    "$MODELS/vae/minimax_h3_video_vae_fp16.safetensors" 5207808496
  download "$HF/Comfy-Org/MiniMax-H3/resolve/main/vae/minimax_h3_audio_vae_fp32.safetensors" \
    "$MODELS/vae/minimax_h3_audio_vae_fp32.safetensors" 605254808

  log "--- B. Turbo LoRA (Kijai/MiniMax-H3_comfy, public, no login) ---"
  download "$HF/Kijai/MiniMax-H3_comfy/resolve/main/loras/minimax_h3_fl2v_lightx2v_turbo_8step_v1.0_resized_avg_rank_24_bf16.safetensors" \
    "$MODELS/loras/minimax_h3_fl2v_lightx2v_turbo_8step_v1.0_resized_avg_rank_24_bf16.safetensors" 364638304
  log "Note: the official Comfy-Org 8-step turbo LoRA is a different, larger file"
  log "(Comfy-Org/MiniMax-H3 loras/minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors,"
  log "1,956,193,000 bytes). The box uses the Kijai lightx2v rank-24 file above."

  log "--- C. NSFW LoRAs with a public Hugging Face mirror (Kutches/minmax) ---"
  download "$HF/Kutches/minmax/resolve/main/MysticXXX_MMH3-V1.safetensors" \
    "$MODELS/loras/MysticXXX_MMH3-V1.safetensors" 596451528
  download "$HF/Kutches/minmax/resolve/main/Minimax_H3_Unlocked_V2.safetensors" \
    "$MODELS/loras/Minimax_H3_Unlocked_V2.safetensors" 298257967
  download "$HF/Kutches/minmax/resolve/main/minimax-h3_fl2v_general_nsfw_3xd.safetensors" \
    "$MODELS/loras/minimax-h3_fl2v_general_nsfw_3xd.safetensors" 697813936
  log "Note: General NSFW came from this HF mirror because Civitai deleted the original file."

  log "--- D. NSFW LoRAs that are Civitai-only (need CIVITAI_TOKEN) ---"
  log "Version and file IDs resolved 2026-11-21 from the Civitai API."
  log "Set CIVITAI_TOKEN in the environment before running; it is never"
  log "written into this file. Files are skipped when no token is set."
  download_civitai "https://civitai.com/api/download/models/3416478?fileId=3309543" \
    "$MODELS/loras/MysticXXX_MMH3-V5.safetensors" 298932824
  download_civitai "https://civitai.com/api/download/models/3416478?fileId=3311427" \
    "$MODELS/loras/MysticXXX_MMH3-V5-ref2va.safetensors" 138339432
  download_civitai "https://civitai.com/api/download/models/3413468?fileId=3305979" \
    "$MODELS/loras/Minimax_H3_Unlocked_V2.1.safetensors" 298258432
  download_civitai "https://civitai.com/api/download/models/3478361?fileId=3384137" \
    "$MODELS/loras/M3_Unlocked_V3.1_B.safetensors" 603106304
  log "Note: the V3.1_B file is really named M3_Unlocked_V3.1_B.safetensors"
  log "on Civitai, not Minimax_H3_Unlocked_V3.1_B.safetensors. The workflow"
  log "still runs without these: Mystic V1 and Unlocked V2 above cover the same slots."

  log "--- E. Ref2VA: skipped by design ---"
  log "minimax_h3_ref2va_pruned_int8_convrot.safetensors (20,970,379,616 bytes) is"
  log "not downloaded. The approved plan deletes it to free 21 GB for Wan 2.2."
  log "To restore it, uncomment the line below:"
  # download "$HF/Comfy-Org/MiniMax-H3/resolve/main/diffusion_models/minimax_h3_ref2va_pruned_int8_convrot.safetensors" \
  #   "$MODELS/diffusion_models/minimax_h3_ref2va_pruned_int8_convrot.safetensors" 20970379616

  log "--- F. Workflow files ---"
  copy_workflows

  log "--- G. Verify part 1 ---"
  verify_file "$MODELS/diffusion_models/minimax_h3_fl2va_pruned_int8_convrot.safetensors" 20970379616
  verify_file "$MODELS/text_encoders/qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors" 15687142551
  verify_file "$MODELS/vae/minimax_h3_video_vae_fp16.safetensors" 5207808496
  verify_file "$MODELS/vae/minimax_h3_audio_vae_fp32.safetensors" 605254808
  verify_file "$MODELS/loras/minimax_h3_fl2v_lightx2v_turbo_8step_v1.0_resized_avg_rank_24_bf16.safetensors" 364638304
  verify_file "$MODELS/loras/MysticXXX_MMH3-V1.safetensors" 596451528
  verify_file "$MODELS/loras/Minimax_H3_Unlocked_V2.safetensors" 298257967
  verify_file "$MODELS/loras/minimax-h3_fl2v_general_nsfw_3xd.safetensors" 697813936
  verify_headers "$MODELS/diffusion_models"
  verify_headers "$MODELS/loras"
  log "Part 1 done. Total downloaded about 44.4 GB."
}

# ---------------------------------------------------------------- part 2
part2() {
  log "=== Part 2: delete Ref2VA, install Wan 2.2 A14B I2V (FP8) ==="

  log "--- A. Delete the unused Ref2VA diffusion model ---"
  local ref2va="$MODELS/diffusion_models/minimax_h3_ref2va_pruned_int8_convrot.safetensors"
  if [ -f "$ref2va" ]; then
    local sz
    sz=$(stat -c%s "$ref2va")
    log "removing $ref2va ($sz bytes, about 21 GB)"
    rm -f "$ref2va"
    log "Ref2VA deleted."
  else
    log "Ref2VA not present, nothing to delete."
  fi
  check_disk 37

  log "--- B. Wan 2.2 files (Comfy-Org/Wan_2.2_ComfyUI_Repackaged, public, no login) ---"
  download "$HF/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files/diffusion_models/wan2.2_i2v_high_noise_14B_fp8_scaled.safetensors" \
    "$MODELS/diffusion_models/wan2.2_i2v_high_noise_14B_fp8_scaled.safetensors" 14294742832
  download "$HF/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files/diffusion_models/wan2.2_i2v_low_noise_14B_fp8_scaled.safetensors" \
    "$MODELS/diffusion_models/wan2.2_i2v_low_noise_14B_fp8_scaled.safetensors" 14294742832
  download "$HF/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors" \
    "$MODELS/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors" 6735906897
  # Wan 2.2 14B uses the Wan 2.1 VAE. wan2.2_vae.safetensors belongs to the
  # 5B TI2V model and is not used by this 14B graph.
  download "$HF/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files/vae/wan_2.1_vae.safetensors" \
    "$MODELS/vae/wan_2.1_vae.safetensors" 253815318

  log "--- C. Workflow files ---"
  copy_workflows

  log "--- D. Verify part 2 ---"
  verify_file "$MODELS/diffusion_models/wan2.2_i2v_high_noise_14B_fp8_scaled.safetensors" 14294742832
  verify_file "$MODELS/diffusion_models/wan2.2_i2v_low_noise_14B_fp8_scaled.safetensors" 14294742832
  verify_file "$MODELS/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors" 6735906897
  verify_file "$MODELS/vae/wan_2.1_vae.safetensors" 253815318
  verify_headers "$MODELS/diffusion_models"
  log "Part 2 done. Total downloaded about 35.6 GB. Ref2VA deletion freed about 21 GB."
}

# ---------------------------------------------------------------- workflows
copy_workflows() {
  local copied=0
  for f in MiniMax-H3-NSFW-FL2VA.json MiniMax-H3-NSFW-FL2VA-v2.json Wan22-NSFW-I2V.json; do
    if [ -f "$SCRIPT_DIR/$f" ]; then
      cp "$SCRIPT_DIR/$f" "$COMFY/user/default/workflows/$f"
      log "copied workflow: $f"
      copied=$((copied + 1))
    else
      log "workflow not next to the script, skipped: $f"
    fi
  done
  if [ "$copied" -eq 0 ]; then
    log "No workflow JSONs found next to the script. Copy them by hand, for example:"
    log "  scp MiniMax-H3-NSFW-FL2VA.json MiniMax-H3-NSFW-FL2VA-v2.json Wan22-NSFW-I2V.json \\"
    log "    root@<host>:<port>:$COMFY/user/default/workflows/"
  fi
}

# ---------------------------------------------------------------- ComfyUI
start_comfyui() {
  log "--- ComfyUI ---"
  log "Note: the image's comfyui.sh self-skips because /etc/portal.yaml is empty,"
  log "so ComfyUI does not auto-start. Launch it by hand on port 8080."
  if curl -fs -o /dev/null "http://127.0.0.1:8080/" 2>/dev/null; then
    log "ComfyUI already answering on port 8080, leaving it alone."
    return 0
  fi
  cd "$COMFY" || { fail "cannot cd to $COMFY"; return 1; }
  nohup "$PY" main.py --listen 0.0.0.0 --port 8080 >"$COMFY/comfyui.log" 2>&1 &
  log "ComfyUI starting (pid $!), log at $COMFY/comfyui.log"
  local i
  for i in $(seq 1 60); do
    if curl -fs -o /dev/null "http://127.0.0.1:8080/" 2>/dev/null; then
      log "ComfyUI is live at http://127.0.0.1:8080/"
      return 0
    fi
    sleep 2
  done
  fail "ComfyUI did not answer on port 8080 within 2 minutes; check $COMFY/comfyui.log"
  return 1
}

# ---------------------------------------------------------------- main
case "$MODE" in
  --wan-only)
    part2
    ;;
  --all)
    part1
    part2
    ;;
  "")
    part1
    ;;
esac

start_comfyui

log "=== Final model inventory ==="
du -sh "$MODELS" 2>/dev/null
find "$MODELS" -name '*.safetensors' -exec ls -lh {} \; | awk '{print $5, $9}'
df -h "$MODELS" | tail -1

if [ "$FAILURES" -gt 0 ]; then
  echo "[rebuild] DONE WITH $FAILURES FAILURE(S). Re-run the script to retry; completed downloads are skipped." >&2
  exit 1
fi
echo "[rebuild] DONE, no failures."
exit 0
