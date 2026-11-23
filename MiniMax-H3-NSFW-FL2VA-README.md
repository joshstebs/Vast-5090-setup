# MiniMax-H3-NSFW-FL2VA

Text-to-video and image-to-video workflow for MiniMax H3 (FL2VA) with the NSFW LoRA.

## v2 and v1: quality settings

Both checked-in graphs are the quality version:

- Canvas: 1344x768. This is H3's native 16:9 size (768 is divisible by 32).
  1280x720 is not valid for H3 because 720 is not divisible by 32.
- Frames: 124 (about 5 seconds at 24 FPS). H3 uses the 17k+5 grid, so the
  valid lengths are 124, 243 and 362 (about 5, 10 and 15 seconds).
- Sampler: `res_multistep`, scheduler `simple`, 20 steps, CFG 1.0.
- Negative prompt: empty. At CFG 1.0 it has no effect, and H3's native graph
  uses a positive-only `BasicGuider`.
- Turbo LoRA: present but bypassed. The 8-step lightx2v turbo LoRA is a Fast
  draft path, not a quality path. Do not run 20 steps with it enabled.
- Sigma shift: video 12, audio 3.

v2 is v1 plus the audio path. v1 is video-only; it has no audio VAE or
VAEDecodeAudio node. The quality settings above are identical in both files.

## Audio (v2 only)

- New VAELoader loads minimax_h3_audio_vae_fp32.safetensors. The audio VAE is
  not connected to MiniMaxH3ImageToVideo; it is only used at decode time.
- New VAEDecodeAudio node decodes the audio half of the same sampled latent the
  video decoder reads. Both decoders branch off the one KSampler output, so
  audio and video stay in sync by construction.
- CreateVideo takes the decoded AUDIO on its optional audio input (fps 24,
  bit depth 8). SaveVideo muxes the audio into the MP4; no ffmpeg step is
  needed.
- H3 generates audio from the prompt. Describe dialogue, sound effects or
  music in the prompt or the clip may come out quiet.

## Fast draft variant (8 steps)

The separate JoshBox graph `workflows/minimax-h3-fast.json` is the supported
Fast path: official 8-step turbo LoRA at strength 1, `res_multistep`, 8 steps,
CFG 1, 1344x768. On this box, the equivalent is:

- Un-bypass the turbo LoRA (node 4, the lightx2v 8-step LoRA).
- Set KSampler steps to 8.
- Keep `res_multistep`, `simple`, CFG 1.0.
- Keep 1344x768 and 124 frames.
- Expect a fast draft, not final quality.

Do not run 8 steps without the turbo LoRA, and do not run 20 steps with it on.

## VRAM caveat

- 1344x768 with audio on a 32 GB card is tight. If a render runs out of memory,
  first drop to 960x544 or 736x416 (both are valid 32-pixel canvases), or cut
  frames to 107 (about 4.5 seconds; 107 is on the 17k+5 grid).
- Do not use 1280x720: it is off the 32-pixel grid and the preflight validator
  rejects it.

## Checking the audio after a render

- Run ffprobe on the saved MP4 and look for an audio stream:
  `ffprobe -hide_banner <file.mp4>` should list a video stream and an audio
  stream (aac, 32 kHz stereo).
- If the MP4 has no audio stream, check that the CreateVideo audio input is
  connected and the prompt describes a sound.

## How to use

- **Text-to-video (default):** the LoadImage node is bypassed. Just edit the
  prompt in the MiniMaxH3ImageToVideo node and queue.
- **Image-to-video:** right-click the LoadImage node, turn Bypass off, pick the
  first-frame image, queue. The image becomes the first frame.

## Settings in this workflow

- Diffusion model: minimax_h3_fl2va_pruned_int8_convrot.safetensors
- Text encoder: qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors (type: minimax)
- Video VAE: minimax_h3_video_vae_fp16.safetensors on this box. JoshBox's
  catalog installs minimax_h3_video_vae_int8_convrot.safetensors; both are
  H3 video VAEs and the validator accepts either `minimax_h3_video_vae_*`.
- Turbo LoRA (lightx2v 8-step): strength 1.0, bypassed in the quality graph
- NSFW LoRA: Mystic XXX V5 FL2VA at 0.5, applied with LoraLoaderModelOnly.
  The author range is 0.2 to 1; 0.2 to 0.6 is the recommended range for this
  graph. Do not patch the Qwen3-VL text encoder with an H3 style LoRA.
- Sampler: res_multistep, scheduler simple, 20 steps, CFG 1.0
- Size: 1344x768, 124 frames (about 5 seconds at 24 FPS)
- Sigma shift: video 12, audio 3 (node defaults)

## Swapping the NSFW LoRA

- NSFW Unlocked V2 / V2.1 / V3.1_B: use 0.5 (author range 0.3 to 1), same
  sampler and steps.
- General NSFW FL2VA: use 0.8 solo.
- Stacking two NSFW LoRAs: drop each to 0.55 to 0.65, keep the turbo LoRA at
  1.0 only in the Fast graph.

## Ref2VA (reference-to-video)

Not in this file. Swap the diffusion model to
minimax_h3_ref2va_pruned_int8_convrot.safetensors, use
MysticXXX_MMH3-V5-ref2va.safetensors, and use the MiniMaxH3ReferenceToVideo
node instead.

## Notes

- Negative prompt is empty on purpose: at CFG 1.0 it has no effect.
- Audio VAE is not used in v1 (video only). v2 wires it in, see above.
- If the box ever restarts, ComfyUI does not auto-start: relaunch it on port
  8080.
