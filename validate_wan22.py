import json, sys

PATH = '/home/hatch/workspace/vast-5090-watch/Wan22-NSFW-I2V.json'
V1 = '/home/hatch/workspace/vast-5090-watch/MiniMax-H3-NSFW-FL2VA.json'

d = json.load(open(PATH))
nodes = {n['id']: n for n in d['nodes']}
assert len(nodes) == len(d['nodes']), 'duplicate node ids'
links = {l[0]: l for l in d['links']}
assert len(links) == len(d['links']), 'duplicate link ids'
assert d['last_node_id'] == max(nodes), 'last_node_id mismatch'
assert d['last_link_id'] == max(links), 'last_link_id mismatch'

errors = []
for lid, (i, src, ss, dst, ds, typ) in links.items():
    if src not in nodes:
        errors.append(f'link {lid}: source node {src} missing'); continue
    if dst not in nodes:
        errors.append(f'link {lid}: target node {dst} missing'); continue
    so = nodes[src]['outputs']
    if ss >= len(so):
        errors.append(f'link {lid}: source slot {ss} out of range on node {src}'); continue
    if so[ss]['type'] != typ:
        errors.append(f'link {lid}: source type {so[ss]["type"]} != {typ}')
    if lid not in so[ss].get('links', []):
        errors.append(f'link {lid}: not listed in source node {src} output {ss}')
    ti = nodes[dst]['inputs']
    if ds >= len(ti):
        errors.append(f'link {lid}: target slot {ds} out of range on node {dst}'); continue
    if ti[ds].get('type') != typ:
        errors.append(f'link {lid}: target type {ti[ds].get("type")} != {typ}')
    if ti[ds].get('link') != lid:
        errors.append(f'link {lid}: target node {dst} input {ds} points at {ti[ds].get("link")}')

for n in d['nodes']:
    for inp in n.get('inputs', []):
        if inp.get('link') is not None and inp['link'] not in links:
            errors.append(f"node {n['id']} input {inp['name']} references missing link {inp['link']}")
    for out in n.get('outputs', []):
        for lid in out.get('links', []):
            if lid not in links:
                errors.append(f"node {n['id']} output {out['name']} references missing link {lid}")

# Widget shapes that must match the official Wan 2.2 I2V template
# (Comfy-Org/workflow_templates video_wan2_2_14B_i2v.json) and ComfyUI source.
by_type = {}
for n in d['nodes']:
    by_type.setdefault(n['type'], []).append(n)
checks = [
    ('CLIPLoader', ['umt5_xxl_fp8_e4m3fn_scaled.safetensors', 'wan', 'default']),
    ('WanImageToVideo', [1280, 720, 121, 1]),
    ('CreateVideo', [24, 8]),
]
for t, want in checks:
    got = by_type[t][0]['widgets_values']
    if got != want:
        errors.append(f'{t} widgets {got} != {want}')
if by_type['LoadImage'][0]['widgets_values'][1] != 'image':
    errors.append('LoadImage second widget is not "image"')
if by_type['UNETLoader'][0]['widgets_values'][0] != 'wan2.2_i2v_high_noise_14B_fp8_scaled.safetensors':
    errors.append('high noise model filename wrong')
if by_type['UNETLoader'][1]['widgets_values'][0] != 'wan2.2_i2v_low_noise_14B_fp8_scaled.safetensors':
    errors.append('low noise model filename wrong')
for n in by_type.get('LoraLoaderModelOnly', []):
    if n.get('mode') != 4:
        errors.append(f"LoRA placeholder node {n['id']} is not bypassed")
    if 'REPLACE_WITH' not in n['widgets_values'][0]:
        errors.append(f"LoRA placeholder node {n['id']} has no REPLACE_WITH filename")

# v1 parity where the node shape is identical
v1 = json.load(open(V1))
v1types = {n['type']: n for n in v1['nodes']}
for t in ['UNETLoader', 'VAELoader', 'CLIPTextEncode', 'VAEDecode', 'SaveVideo']:
    mine = by_type.get(t, [])
    ref = v1types.get(t)
    if ref is not None and mine:
        if len(mine[0].get('widgets_values', [])) != len(ref.get('widgets_values', [])):
            errors.append(f'widget count mismatch on {t}')

print(f'nodes: {len(nodes)}, links: {len(links)}')
print('bypassed placeholder LoRA nodes:', [n['id'] for n in d['nodes'] if n.get('mode') == 4])
if errors:
    print('ERRORS:')
    for e in errors:
        print(' -', e)
    sys.exit(1)
print('VALIDATION PASSED: all links resolve, slot types match, no dangling references')
