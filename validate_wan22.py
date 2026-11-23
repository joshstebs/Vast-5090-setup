"""Preflight the checked-in Wan 2.2 A14B and MiniMax H3 UI workflows.

Run from anywhere:

    python3 validate_wan22.py

The same model rules are enforced at render time by JoshBox's
vast/workflow_preflight.py. This script catches a bad graph in the setup repo
before it is copied to a GPU.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
WAN = ROOT / "Wan22-NSFW-I2V.json"
H3_V2 = ROOT / "MiniMax-H3-NSFW-FL2VA-v2.json"
H3_V1 = ROOT / "MiniMax-H3-NSFW-FL2VA.json"


def load(path: Path):
    try:
        return json.loads(path.read_text())
    except (OSError, ValueError) as exc:
        raise SystemExit(f"{path.name}: cannot read workflow: {exc}") from exc


def node(graph, node_id):
    return next((item for item in graph["nodes"] if item["id"] == node_id), None)


def by_type(graph, kind):
    return [item for item in graph["nodes"] if item["type"] == kind]


def one(graph, kind):
    found = by_type(graph, kind)
    if len(found) != 1:
        raise AssertionError(f"expected one {kind} node, found {len(found)}")
    return found[0]


def check_structure(graph, name):
    errors = []
    nodes = {item["id"]: item for item in graph.get("nodes", [])}
    links = {item[0]: item for item in graph.get("links", [])}
    if len(nodes) != len(graph.get("nodes", [])):
        errors.append("duplicate node ids")
    if len(links) != len(graph.get("links", [])):
        errors.append("duplicate link ids")
    if not nodes or graph.get("last_node_id") != max(nodes):
        errors.append("last_node_id mismatch")
    if not links or graph.get("last_link_id") != max(links):
        errors.append("last_link_id mismatch")

    for link_id, (_, source, source_slot, target, target_slot, kind) in links.items():
        if source not in nodes:
            errors.append(f"link {link_id}: source node {source} missing")
            continue
        if target not in nodes:
            errors.append(f"link {link_id}: target node {target} missing")
            continue
        outputs = nodes[source].get("outputs", [])
        inputs = nodes[target].get("inputs", [])
        if source_slot >= len(outputs):
            errors.append(f"link {link_id}: source slot {source_slot} out of range")
            continue
        if target_slot >= len(inputs):
            errors.append(f"link {link_id}: target slot {target_slot} out of range")
            continue
        if outputs[source_slot].get("type") != kind:
            errors.append(f"link {link_id}: source type mismatch")
        if inputs[target_slot].get("type") != kind:
            errors.append(f"link {link_id}: target type mismatch")
        if link_id not in outputs[source_slot].get("links", []):
            errors.append(f"link {link_id}: missing from source output links")
        if inputs[target_slot].get("link") != link_id:
            errors.append(f"link {link_id}: target input points elsewhere")

    for item in graph.get("nodes", []):
        for input_slot in item.get("inputs", []):
            if input_slot.get("link") is not None and input_slot["link"] not in links:
                errors.append(f"node {item['id']} input {input_slot['name']} has a missing link")
        for output_slot in item.get("outputs", []):
            for link_id in output_slot.get("links", []):
                if link_id not in links:
                    errors.append(f"node {item['id']} output {output_slot['name']} has a missing link")
    if errors:
        raise AssertionError(f"{name}: " + "; ".join(errors))


def check_wan(graph):
    check_structure(graph, "Wan22-NSFW-I2V.json")
    errors = []

    vae = one(graph, "VAELoader")["widgets_values"]
    if vae != ["wan_2.1_vae.safetensors"]:
        errors.append(f"Wan 14B VAE is {vae}; expected ['wan_2.1_vae.safetensors']")

    video = one(graph, "WanImageToVideo")["widgets_values"]
    if video != [1280, 720, 81, 1]:
        errors.append(f"Wan 14B WanImageToVideo is {video}; expected [1280, 720, 81, 1]")

    create = one(graph, "CreateVideo")["widgets_values"]
    if create != [16, 8]:
        errors.append(f"Wan 14B CreateVideo is {create}; expected [16, 8]")

    samplers = sorted(by_type(graph, "KSamplerAdvanced"), key=lambda item: item["id"])
    if len(samplers) != 2:
        errors.append(f"Wan 14B needs two KSamplerAdvanced passes; found {len(samplers)}")
    else:
        expected = {
            "high": ["enable", 123456789, "randomize", 30, 3.5, "euler", "simple", 0, 15, "enable"],
            "low": ["disable", 0, "fixed", 30, 3.5, "euler", "simple", 15, 30, "disable"],
        }
        if samplers[0]["widgets_values"] != expected["high"]:
            errors.append(f"Wan high-noise sampler is {samplers[0]['widgets_values']}; expected {expected['high']}")
        if samplers[1]["widgets_values"] != expected["low"]:
            errors.append(f"Wan low-noise sampler is {samplers[1]['widgets_values']}; expected {expected['low']}")

    for item in by_type(graph, "ModelSamplingSD3"):
        if item["widgets_values"] != [5]:
            errors.append(f"Wan ModelSamplingSD3 shift is {item['widgets_values']}; expected [5]")

    unets = [item["widgets_values"][0] for item in by_type(graph, "UNETLoader")]
    if sorted(unets) != sorted([
        "wan2.2_i2v_high_noise_14B_fp8_scaled.safetensors",
        "wan2.2_i2v_low_noise_14B_fp8_scaled.safetensors",
    ]):
        errors.append(f"Wan UNET pair is {unets}")

    for item in by_type(graph, "LoraLoaderModelOnly"):
        if item.get("mode") != 4:
            errors.append(f"Wan LoRA node {item['id']} must stay bypassed")
        if not str(item["widgets_values"][0]).startswith("REPLACE_WITH"):
            errors.append(f"Wan LoRA node {item['id']} has no REPLACE_WITH placeholder")
    return errors


def check_h3(graph, name, has_audio):
    check_structure(graph, name)
    errors = []

    video = one(graph, "MiniMaxH3ImageToVideo")["widgets_values"]
    if video[-3:] != [1344, 768, 124]:
        errors.append(f"H3 canvas/frames are {video[-3:]}; expected [1344, 768, 124]")
    if 720 in video[-3:-1]:
        errors.append("H3 1280x720 is invalid: 720 is not divisible by 32")

    sampler = one(graph, "KSampler")["widgets_values"]
    if sampler[2:] != [20, 1, "res_multistep", "simple", 1]:
        errors.append(f"H3 sampler is {sampler[2:]}; expected [20, 1, 'res_multistep', 'simple', 1]")

    vaes = [item["widgets_values"][0] for item in by_type(graph, "VAELoader")]
    if not any(value.startswith("minimax_h3_video_vae") for value in vaes):
        errors.append(f"H3 has no minimax_h3_video_vae_* VAE; found {vaes}")
    if has_audio and "minimax_h3_audio_vae_fp32.safetensors" not in vaes:
        errors.append("H3 v2 is missing minimax_h3_audio_vae_fp32.safetensors")

    turbo = node(graph, 4)
    if not turbo or turbo["type"] != "LoraLoader" or turbo.get("mode") != 4:
        errors.append("H3 turbo LoRA node 4 must be a bypassed LoraLoader")

    style = node(graph, 5)
    if not style or style["type"] != "LoraLoaderModelOnly":
        errors.append("H3 style LoRA must use LoraLoaderModelOnly")
    elif style["widgets_values"] != ["MysticXXX_MMH3-V5.safetensors", 0.5]:
        errors.append(f"H3 style LoRA is {style['widgets_values']}; expected Mystic V5 at 0.5")
    elif [slot.get("name") for slot in style.get("inputs", [])] != ["model"]:
        errors.append("H3 style LoRA must have only a model input (no CLIP patch)")

    negative = node(graph, 8)
    if negative and negative.get("widgets_values") not in ([], [""]):
        errors.append("H3 negative prompt must be empty at CFG 1")

    for item in by_type(graph, "MiniMaxH3SigmaShift"):
        if item["widgets_values"] != [12, 3]:
            errors.append(f"H3 sigma shift is {item['widgets_values']}; expected [12, 3]")

    create = one(graph, "CreateVideo")["widgets_values"]
    expected_create = [24, 8] if has_audio else [24]
    if create != expected_create:
        errors.append(f"H3 CreateVideo is {create}; expected {expected_create}")

    links = {item[0]: item for item in graph["links"]}
    if 4 in links:
        errors.append("H3 CLIP still routes through the old LoraLoader (link 4 must be gone)")
    for link_id in (6, 8):
        if links.get(link_id, [None, None, None, None, None])[1:3] != [4, 1]:
            errors.append(f"H3 CLIP link {link_id} must come from bypassed turbo node 4")
    return errors


def main():
    all_errors = []
    for label, path, checker in (
        ("Wan 2.2 14B", WAN, check_wan),
        ("MiniMax H3 v2", H3_V2, lambda graph: check_h3(graph, "MiniMax-H3-NSFW-FL2VA-v2.json", True)),
        ("MiniMax H3 v1", H3_V1, lambda graph: check_h3(graph, "MiniMax-H3-NSFW-FL2VA.json", False)),
    ):
        try:
            errors = checker(load(path))
        except AssertionError as exc:
            errors = [str(exc)]
        if errors:
            all_errors.extend(f"{label}: {error}" for error in errors)
        else:
            print(f"{label}: OK")

    if all_errors:
        print("\nPREFLIGHT FAILED:", file=sys.stderr)
        for error in all_errors:
            print(" - " + error, file=sys.stderr)
        return 1
    print("VALIDATION PASSED: native frame grids, VAEs, CFG, samplers and LoRA wiring match")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
