# vast-5090-setup

Rebuild scripts and ComfyUI workflows for the Vast.ai RTX 5090 video box.
Private. Nothing here is a secret, but the Civitai token is never stored in
this repo.

## Files

- `rebuild-comfyui-5090.sh` - rebuilds the box from a fresh instance.
  No arg installs MiniMax H3, `--wan-only` deletes Ref2VA and installs
  Wan 2.2, `--all` does both. Skips files already present at the right
  size, resumes partial downloads, verifies sizes and safetensors headers,
  starts ComfyUI on port 8080 at the end.
- `MiniMax-H3-NSFW-FL2VA.json` - v1 H3 workflow, video only.
- `MiniMax-H3-NSFW-FL2VA-v2.json` - v2 H3 workflow, adds the audio VAE
  path so renders keep their audio track. Use this one.
- `MiniMax-H3-NSFW-FL2VA-README.md` - H3 settings, audio notes, VRAM
  fallbacks.
- `Wan22-NSFW-I2V.json` - Wan 2.2 A14B image-to-video workflow,
  1280x720, 121 frames, 20 steps in two passes. No audio.
- `Wan22-NSFW-I2V-README.md` - Wan settings and LoRA candidates.
- `validate_wan22.py` - validates the Wan workflow JSON.

## Notes

- Four NSFW LoRAs are Civitai-only and need an API token to download:
  Mystic XXX v5 FL2VA, Mystic XXX v5 Ref2VA, Unlocked V2.1, Unlocked
  V3.1_B. The rebuild script has commented template lines for them.
  The workflows run without them.
- The box's disk is the day-to-day copy. The durable model backup lives
  in Cloudflare R2. This repo holds the small files only.
- Instance: Vast.ai 61663440, RTX 5090, stopped. Storage about $0.44/day.
