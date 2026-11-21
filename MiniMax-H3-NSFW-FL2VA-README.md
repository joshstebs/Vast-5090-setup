# MiniMax-H3-NSFW-FL2VA

Text-to-video and image-to-video workflow for MiniMax H3 (FL2VA) with the NSFW LoRAs.

## v2: audio (MiniMax-H3-NSFW-FL2VA-v2.json)

v2 is v1 plus the audio path. Nothing else changed: same diffusion model, text encoder, LoRA strengths, 8 steps, 1280x720, 124 frames.

What changed:
- New VAELoader loads minimax_h3_audio_vae_fp32.safetensors (already on the box, 0.61 GB). The audio VAE is not connected to MiniMaxH3ImageToVideo, it is only used at decode time.
- New VAEDecodeAudio node decodes the audio half of the same sampled latent the video decoder reads. Both decoders branch off the one KSampler output, so audio and video stay in sync by construction. That is why v1 came out silent: VAEDecode only reads the video half, and the audio half was generated every run and then thrown away.
- CreateVideo now takes the decoded AUDIO on its optional audio input (fps 24, bit depth 8). SaveVideo is unchanged: the audio is muxed into the MP4 by CreateVideo, so no ffmpeg step is needed.
- The prompt in MiniMaxH3ImageToVideo now describes the sound. H3 generates audio from the prompt, so describe the dialogue, sound effects, or music in the prompt or the clip may come out quiet. Edit the Audio sentence to match each scene.

Note on steps: v1 already ran 8 steps with the 8-step turbo LoRA, not 4. The 4-step turbo LoRA is a different file and is not in this workflow.

## Max-quality variant (20 steps, no turbo LoRA)

- Bypass the turbo LoraLoader (node 4, the lightx2v 8-step LoRA), keep Mystic V5 at 0.5.
- KSampler steps 8 to 20, keep euler_ancestral, scheduler simple, CFG 1.0.
- Keep 1280x720, 124 frames (or 1344x768, the official 768p canvas).
- Expect roughly 2 to 3 times the render time of the 8-step run. The 10 second 420p clip took 89 seconds at 8 steps, so a 5 second 720p clip at 20 steps will take several minutes.
- Do not run 20 steps with the turbo LoRA still on: the turbo LoRA is distilled for few-step sampling and extra steps with it on will hurt quality.

## VRAM caveat

- 720p with audio on a 32 GB card is tight. The earlier 10 second 420p render used 25.5 of 32.6 GB with video only, and the audio VAE decode adds more on top.
- If a render runs out of memory, first drop to 960x544, or cut frames to 107 (about 4.5 seconds). Either change frees a lot of VRAM. If it still fails, drop to 736x416, the size that already rendered fine.

## Checking the audio after a render

- Run ffprobe on the saved MP4 and look for an audio stream: ffprobe -hide_banner <file.mp4> should list a video stream and an audio stream (aac, 32 kHz stereo).
- If the MP4 has no audio stream, check that the CreateVideo audio input is connected and the prompt describes a sound.

## How to use

- **Text-to-video (default):** the LoadImage node is bypassed. Just edit the prompt in the MiniMaxH3ImageToVideo node and queue.
- **Image-to-video:** right-click the LoadImage node, turn Bypass off, pick your first-frame image, queue. The image becomes the first frame.

## Settings in this workflow

- Diffusion model: minimax_h3_fl2va_pruned_int8_convrot.safetensors
- Text encoder: qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors (type: minimax)
- Video VAE: minimax_h3_video_vae_fp16.safetensors
- Turbo LoRA (lightx2v 8-step): strength 1.0
- NSFW LoRA: Mystic XXX V5 FL2VA at 0.5 (author range 0.2-1)
- Sampler: euler_ancestral, scheduler simple, 8 steps, CFG 1.0
- Size: 1280x720, 124 frames (about 5 seconds at 24 fps)
- Sigma shift: video 12, audio 3 (node defaults)

## Swapping the NSFW LoRA

- NSFW Unlocked V2 / V2.1 / V3.1_B: use 0.5 (author range 0.3-1), same sampler and steps.
- General NSFW FL2VA: use 0.8 solo.
- Stacking two NSFW LoRAs: drop each to 0.55-0.65, keep the turbo LoRA at 1.0.

## Ref2VA (reference-to-video)

Not in this file. Swap the diffusion model to minimax_h3_ref2va_pruned_int8_convrot.safetensors,
use MysticXXX_MMH3-V5-ref2va.safetensors, and use the MiniMaxH3ReferenceToVideo node instead.

## Notes

- Negative prompt is empty on purpose: at CFG 1.0 it has no effect.
- Audio VAE is not used in v1 (video only). v2 wires it in, see above.
- If the box ever restarts, ComfyUI does not auto-start: relaunch it on port 8080.
