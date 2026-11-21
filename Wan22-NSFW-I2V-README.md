# Wan 2.2 A14B NSFW image-to-video (Wan22-NSFW-I2V.json)

Image-to-video workflow for Wan 2.2 A14B in ComfyUI, adapted from the official
Comfy-Org template (Comfy-Org/workflow_templates,
templates/video_wan2_2_14B_i2v.json). Same shape as the H3 workflows: flat
node list, validated links, no turbo-mode switch machinery.

## Settings in this workflow

- Diffusion models: wan2.2_i2v_high_noise_14B_fp8_scaled.safetensors and
  wan2.2_i2v_low_noise_14B_fp8_scaled.safetensors (14.29 GB each)
- Text encoder: umt5_xxl_fp8_e4m3fn_scaled.safetensors (type: wan)
- VAE: wan2.2_vae.safetensors (the official template uses wan_2.1_vae instead;
  either works, this file uses wan2.2_vae as installed by the rebuild script)
- Sampler: two KSamplerAdvanced passes, high-noise expert first, low-noise
  expert second. 20 steps total, split 0 to 10 then 10 to 20, CFG 1.0,
  euler, scheduler simple, ModelSamplingSD3 shift 5.0 on both experts
- Size: 1280x720, 121 frames (about 5 seconds at 24 fps)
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

- Put the HIGH file in node 3 (LoraLoaderModelOnly, after the high-noise
  UNETLoader) and the LOW file in node 4 (after the low-noise UNETLoader).
- Right-click each node and turn Bypass off.
- Strength 1.0 is the usual starting point. Drop to 0.5 to 0.8 if the motion
  gets mushy.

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

- First drop to 960x544, or cut length to 81 frames (about 3.4 seconds at
  24 fps, the length Wan was trained around).
- The two FP8 experts plus the umt5 encoder are heavy: at 720p the render
  needs most of the 32 GB card. Do not run H3 and Wan renders at the same time.

## First render time

- Without a lightning LoRA, a 720p 121-frame render at 20 steps takes roughly
  8 to 10 minutes on this card. For a quick smoke test, run 640x640 at
  81 frames first (a few minutes), then go to 720p.
- A 4-step lightx2v LoRA exists for Wan 2.2 I2V and cuts renders to about
  70 to 100 seconds, but it is built for 4-step sampling and users report it
  kills motion and causes ghosting. Not installed. Add it later only if speed
  matters more than motion quality.

## Checking the output

- SaveVideo writes Wan22_NSFW_I2V files to ComfyUI/output/video/.
- Play the clip and check the motion holds together for the full 5 seconds.
  Wan drifts on long clips; if the end of the clip falls apart, shorten to
  81 frames.
