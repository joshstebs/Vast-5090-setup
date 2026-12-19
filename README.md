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
- `MiniMax-H3-NSFW-FL2VA.json` - v1 H3 workflow, video only. Quality
  settings: 1344x768, 124 frames at 24 FPS, 20 steps, res_multistep, CFG 1,
  no turbo LoRA, model-only Mystic V5 at 0.5.
- `MiniMax-H3-NSFW-FL2VA-v2.json` - v2 H3 workflow, adds the audio VAE
  path so renders keep their audio track. Same quality settings as v1.
  Use this one.
- `MiniMax-H3-NSFW-FL2VA-README.md` - H3 settings, audio notes, Fast draft,
  VRAM fallbacks.
- `Wan22-NSFW-I2V.json` - Wan 2.2 A14B image-to-video workflow,
  1280x720, 81 frames at 16 FPS, 30 steps split 15/15, CFG 3.5,
  `wan_2.1_vae.safetensors`. No audio.
- `Wan22-NSFW-I2V-README.md` - Wan settings and LoRA candidates.
- `validate_wan22.py` - preflights both the Wan and H3 workflow JSONs:
  native frame grids, VAE families, CFG, samplers, step splits and LoRA
  wiring.

## Notes

- Four NSFW LoRAs are Civitai-only and need an API token to download:
  Mystic XXX v5 FL2VA, Mystic XXX v5 Ref2VA, Unlocked V2.1, Unlocked
  V3.1_B. The rebuild script downloads them only when `CIVITAI_TOKEN`
  is set in the environment, and skips them otherwise. The workflows run
  without them.
- The box's disk is the day-to-day copy. The durable model backup lives
  in Cloudflare R2. This repo holds the small files only.
- Instance: Vast.ai 61663440, RTX 5090, stopped. Storage about $0.44/day.
