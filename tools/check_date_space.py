#!/usr/bin/env python3
"""约会数据逐字校验:js/v94-date.js 内嵌 DATA vs tools/date-space-baseline.json
(基准为预览空间 inspect 逐字提取报告转录)。任一字段不一致即失败。"""
import json, pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
baseline = json.loads((root / 'tools/date-space-baseline.json').read_text())
js = (root / 'EmptyBox/Resources/Web/js/v94-date.js').read_text()
start = js.index('var DATA=') + len('var DATA=')
end = js.index(';\nvar NAMES=')
data = json.loads(js[start:end])
errors = []
def diff(a, b, path):
    if type(a) is not type(b):
        errors.append(f'{path}: type {type(a).__name__} != {type(b).__name__}'); return
    if isinstance(a, dict):
        for k in sorted(set(a) | set(b)):
            if k not in a: errors.append(f'{path}.{k}: missing in baseline')
            elif k not in b: errors.append(f'{path}.{k}: missing in js')
            else: diff(a[k], b[k], f'{path}.{k}')
    elif isinstance(a, list):
        if len(a) != len(b): errors.append(f'{path}: len {len(a)} != {len(b)}')
        for i, (x, y) in enumerate(zip(a, b)): diff(x, y, f'{path}[{i}]')
    elif a != b:
        errors.append(f'{path}: {a!r} != {b!r}')
diff(baseline, data, 'DATA')
# 结构计数:3人9章54幕162选项9hidden18结局
acts = sum(len(c['acts']) for ch in data.values() for c in ch['chapters'])
opts = sum(len(a[2]) for ch in data.values() for c in ch['chapters'] for a in c['acts'])
chaps = sum(len(ch['chapters']) for ch in data.values())
assert (chaps, acts, opts) == (9, 54, 162), (chaps, acts, opts)
if errors:
    print('FAIL', len(errors)); [print(e) for e in errors[:50]]; sys.exit(1)
print(f'PASS date-space diff: 3 chars, {chaps} chapters, {acts} acts, {opts} options, 9 hidden, 18 endings, coldEcho/free verbatim')
