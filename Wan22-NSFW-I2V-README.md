# Wan 2.2 A14B NSFW image-to-video (Wan22-NSFW-I2V.json)

Image-to-video workflow for Wan 2.2 A14B in ComfyUI, adapted from the official
Comfy-Org template (Comfy-Org/workflow_templates,
templates/video_wan2_2_14B_i2v.json). Same shape as the H3 workflows: flat
node list, validated links, no turbo-mode switch machinery.

## Settings in this workflow

- Diffusion models: wan2.2_i2v_high_noise_14B_fp8_scaled.safetensors and
  wan2.2_i2v_low_noise_14B_fp8_scaled.safetensors (14.29 GB each)
- Text encoder: umt5_xxl_fp8_e4m3fn_scaled.safetensors (type: wan)
- VAE: wan_2.1_vae.safetensors. This is the VAE the Wan 2.2 14B I2V template
  and model card use. `wan2.2_vae.safetensors` belongs to the 5B TI2V model;
  loading it here is a model/VAE mismatch and is rejected by the preflight
  validator.
- Sampler: two KSamplerAdvanced passes, high-noise expert first, low-noise
  expert second. 30 steps total, split 0 to 15 then 15 to 30, CFG 3.5,
  euler, scheduler simple, ModelSamplingSD3 shift 5.0 on both experts.
  CFG 1.0 is only correct with a 4- or 8-step Lightning/distill LoRA, not with
  the base model.
- Size: 1280x720, 81 frames (about 5 seconds at 16 FPS). Wan 2.2 14B is trained
  around 81 frames at 16 FPS. Running 121 frames at 24 FPS produces a clip that
  plays too fast, burns the first frames into the motion, and drifts at the
  tail.
- No audio: Wan 2.2 generates silent video. H3 is the model to use when the
  clip needs sound.

## How to use

- Upload a start-frame image in the LoadImage node (it is the first frame).
  A realistic still from Flux or Qwen-Image gives the most realistic result.
- Edit the positive prompt in the CLIPTextEncode node and queue.
- The negative prompt is a standard Wan negative list. Edit freely.

## NSFW LoRA slots (nodes 3 and 4, bypassed placeholders)

Wan 2.2 I2V A14B LoRAs come as HIGH and LOW files, one per expert. This
workflow has both slots built in and bypassed, so it runs clean with no LoRA
loaded. To use an NSFW LoRA:

- Put the LOW file in node 4 (LoraLoaderModelOnly, after the low-noise
  UNETLoader). Start at 0.5 to 0.8 if motion gets mushy.
- Do not apply an active LoRA to the high-noise expert (node 3). The
  high-noise LoRA can override the starting image and break the I2V first
  frame; the low-noise expert is the safe place for style and NSFW LoRAs.
- Right-click node 4 and turn Bypass off.
- A matching high/low pair trained for 14B can be used, but the high-noise
  slot is intentionally left bypassed for image-to-video.

## NSFW LoRA candidates (not downloaded, pick first)

All three are Civitai-first. Mature files on Civitai need an API token to
download (civitai.com account settings, then add ?token=YOUR_TOKEN to the
download URL). WAN General NSFW also has a Hugging Face mirror.

- WAN General NSFW by CubeyAI. The most-downloaded general pack, about
  403,000 downloads on Civitai, 585 MB, author strength 1.0. Tested to turn
  an explicit prompt from cut-away into a full render. First pick for an
  all-in-one LoRA. HF mirror exists.
- SmoothMix Animations by DigitalPastel. About 111,600 downloads, 293 MB,
  author strength 0.5 to 0.8. Second general pack, lighter touch.
- DR34ML4Y All-In-One NSFW by c0ur4ge. About 55,000 high-noise and 50,000
  low-noise downloads. Trained to work across H3, Wan, and LTX 2, so it is
  the one pick if the same LoRA should cover both models on this box.

## If a render runs out of memory

- First drop to 960x544, or keep 1280x720 and stay at 81 frames.
- The two FP8 experts plus the umt5 encoder are heavy: at 720p the render
  needs most of the 32 GB card. Do not run H3 and Wan renders at the same time.

## First render time

- Without a lightning LoRA, a 720p 81-frame render at 30 steps is longer than
  the old 20-step recipe. Benchmark one clip on the current card before
  committing to a batch.
- For a quick smoke test, run 640x640 at 81 frames first (a few minutes), then
  go to 720p.
- A 4-step lightx2v LoRA exists for Wan 2.2 I2V and cuts renders sharply, but
  it is built for 4-step sampling and users report it kills motion and causes
  ghosting. It is not installed. If you add one, the validator expects CFG 1.0
  and a matching 4-step or 8-step split; do not leave CFG at 3.5.

## Checking the output

- SaveVideo writes Wan22_NSFW_I2V files to ComfyUI/output/video/.
- Play the clip and check the motion holds together for the full 5 seconds.
  Wan drifts on longer clips; 81 frames at 16 FPS is the native length.

## Verified VAE fix test

The Wan 2.1 VAE swap was tested on the evening of November 21, 2026 EST and
recorded again on November 22. The workflow had used `wan2.2_vae` while the
Wan 2.2 I2V model is built on the Wan 2.1 latent space. Switching to
`wan_2.1_vae.safetensors` (253,815,318 bytes) fixed the render. The saved test
clip was `output/Wan22_NSFW_I2V_00001_.mp4`: 311,641 bytes, 640x640, 81 frames,
3.375 seconds, verified with ffprobe.
