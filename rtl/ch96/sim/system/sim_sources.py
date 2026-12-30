#!/usr/bin/env python3
"""sim_sources.py OUTDIR FILES...   prints the files, with changed copies in OUTDIR where Verilator needs them.

* A register declared with an initial value inside an always block: Verilator repeats the initialisation on every
  pass, Quartus uses it once as the power-up value. The value is dropped (values other than 0 are reported).
* A few registers are written with '=' in one clocked block and read in another. Quartus builds flip-flops, in
  Verilator the result depends on the order of the blocks. They become '<='.
* video_mixer.sv declares the colours inside an unnamed generate block and uses them outside. Quartus finds them there,
  Verilator takes nets of its own and the picture stays black. The declaration moves out of the block."""
import os, re, sys

ORDER = {'agnus_copper.v': 'copjmp1|copjmp2|strobe1|strobe2|strobe', 'paula_floppy_fifo.v': 'out', 'userio.v': 'joy1enable'}
outdir = sys.argv[1]
result = []
for path in sys.argv[2:]:
    with open(path, encoding='latin-1', newline='') as f:
        original = f.read()
    text = original
    names = ORDER.get(os.path.basename(path))
    if names:
        text, n = re.subn(r'(?m)^((?:[^/\n]*?[\s;)])(?:%s))\s*=(?!=)' % names, r'\1 <=', text)
        if not n: sys.exit(f'sim_sources.py: {path} changed, check ORDER')
    if os.path.basename(path) == 'video_mixer.sv':
        text, n = re.subn(r'wire \[(?:7|DWIDTH):0\] ([RGB]_in) *=', r'assign \1 =', text)
        if n != 6: sys.exit(f'sim_sources.py: {path} changed, check the colours')
        text = text.replace('generate', 'wire [7:0] R_in, G_in, B_in;\ngenerate', 1)
    lines = text.split('\n')
    depth = 0
    inside = comment = False
    for i, line in enumerate(lines):
        code = re.sub(r'//.*', '', line)
        if comment:
            if '*/' not in code: continue
            code = code.split('*/', 1)[1]
            comment = False
        code = re.sub(r'/\*.*?\*/', '', code)
        if '/*' in code:
            code = code.split('/*', 1)[0]
            comment = True
        code = re.sub(r'"[^"]*"', '""', code)
        if not inside and re.search(r'\balways(_ff|_comb|_latch)?\b', code):
            inside, depth = True, 0
        if not inside: continue
        if depth > 0 and re.match(r'\s*(reg|integer|logic|bit)\b[^;]*=[^=][^;]*;', code) and '<=' not in code.split(';')[0]:
            lines[i] = re.sub(r'\s*=\s*([^,;]+)', '', line.split('//')[0])
            values = re.findall(r'=\s*([^,;]+)', code)
            if any(re.sub(r"\d*'[bhdo]?|_", '', v.strip()).strip('0') for v in values):
                print(f'initial value dropped: {path}:{i+1}: {line.strip()}', file=sys.stderr)
        depth += len(re.findall(r'\bbegin\b|\bcase[xz]?\b|\bfork\b', code)) - len(re.findall(r'\bend\b|\bendcase\b|\bjoin\b', code))
        if depth <= 0 and (re.search(r'\bend\b', code) or ';' in code): inside = False
    text = '\n'.join(lines)
    if text == original:
        result.append(path)
    else:
        copy = os.path.join(outdir, os.path.basename(path))
        with open(copy, 'w', encoding='latin-1', newline='') as f:
            f.write(text)
        result.append(copy)
print(' '.join(result))
