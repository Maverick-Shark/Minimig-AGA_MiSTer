#!/usr/bin/env python3
"""Builds the board test, a 512 KB file that Main loads in place of a Kickstart.

  boardtest.py OUT.rom [--results FILE] [--quick]

It holds monitor.s and random programs of prog68k.py for every CPU class and Fast RAM size. FILE has the results the
programs must give, lines "SIG seed key result" from the simulation (run_board.sh makes it). --quick shrinks the
memory tests for the simulation.
"""
import argparse, os, struct, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..'))
import prog68k

BASE, SIZE, PROGS = 0xF80000, 0x80000, 0x8000       # the programs start at BASE + PROGS
SEEDS = range(301, 309)
FONT = {                                            # five columns, the lowest bit on top
    '+': '08083E0808', ',': '0050300000', '-': '0808080808', '.': '0060600000', '/': '2010080402', ':': '0036360000',
    '0': '3E5149453E', '1': '00427F4000', '2': '4261514946', '3': '2141454B31', '4': '1814127F10', '5': '2745454539',
    '6': '3C4A494930', '7': '0171090503', '8': '3649494936', '9': '064949291E',
    'A': '7E1111117E', 'B': '7F49494936', 'C': '3E41414122', 'D': '7F4141221C', 'E': '7F49494941', 'F': '7F09090901',
    'G': '3E4149497A', 'H': '7F0808087F', 'I': '00417F4100', 'J': '2040413F01', 'K': '7F08142241', 'L': '7F40404040',
    'M': '7F020C027F', 'N': '7F0408107F', 'O': '3E4141413E', 'P': '7F09090906', 'Q': '3E4151215E', 'R': '7F09192946',
    'S': '4649494931', 'T': '01017F0101', 'U': '3F4040403F', 'V': '1F2040201F', 'W': '3F4038403F', 'X': '6314081463',
    'Y': '0708700807', 'Z': '6151494543'}


def run(tool, *args): return subprocess.check_output([prog68k.TOOLS + tool, *args], text=True)


def link(tmp, asm, sections, flags=()):
    """Assemble ASM, place SECTIONS {name: address} and return their contents and the symbols."""
    s, o, ld, elf, raw = (os.path.join(tmp, x) for x in ('p.s', 'p.o', 'p.ld', 'p.elf', 'p.bin'))
    with open(s, 'w') as f: f.write(asm)
    with open(ld, 'w') as f:
        f.write('SECTIONS { ' + ' '.join(f'{n} {a:#x} : {{ *({n}) }}' for n, a in sections.items()) + ' }')
    run('as', '-m68030', *flags, '-o', o, s)
    subprocess.check_call([prog68k.TOOLS + 'ld', '-T', ld, '-e', '0', '-o', elf, o], stderr=subprocess.DEVNULL)
    out = {}
    for n in sections:
        run('objcopy', '-O', 'binary', '-j', n, elf, raw)
        with open(raw, 'rb') as f: d = f.read()
        out[n] = d + b'\0' * (-len(d) % 4)
    return out, {l.split()[2]: int(l.split()[0], 16) for l in run('nm', elf).splitlines() if len(l.split()) == 3}


def program(tmp, seed, mb, c030, at):
    """One random program with its ROM part at AT: the segments [(to, data)], the ROM part and the table entry's rest."""
    p = prog68k.gen_random(None, seed, mb, c030, True, parts=True)
    asm = f'''	.section .fasta,"ax"
main:	move.w #0x2000,%sr
	moveq #1,%d0
	moveq #3,%d1
{p['calls']}
	move.w #0x2700,%sr
	rts
	.section .fastb,"ax"
{p['irq']}
{p['code']}
'''.replace('0xdff182', '0x7f0')
    sect = {'.chipc': 0x20000, '.fasta': 0x210000, '.fastb': p['fastb'], '.romc': at}
    d, sym = link(tmp, asm, sect)
    top, fill = 0x200000 + (mb << 20), []
    for w in sorted(p['W']):                        # what the programs may read around their windows
        a, b = w & ~0x7FF, min(w + 0x1E8, top) if w > 0x200000 else w + 0x1E8
        if fill and a <= fill[-1][1]: fill[-1][1] = max(b, fill[-1][1])
        else: fill.append([a, b])
    assert all(b <= p['stack'] - 0x200 or a >= p['stack'] + 0xC00 for a, b in fill)
    return ([(a, d[n]) for n, a in sect.items() if n != '.romc' and d[n]], d['.romc'],
            (sym['main'], sym['irq'], p['stack']), fill, p['W'], p['cop'])


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('out')
    ap.add_argument('--results')
    ap.add_argument('--quick', action='store_true')
    a = ap.parse_args()
    want = {}
    if a.results:
        with open(a.results) as f:
            for l in f:
                t = l.split()
                if len(t) == 4 and t[0] == 'SIG': want[int(t[2], 16), int(t[1], 16)] = int(t[3], 16)
    rom = bytearray(b'\xff' * SIZE)
    pos, table, cop = PROGS, [], None

    def put(d):
        nonlocal pos
        at = pos
        assert at + len(d) <= SIZE, 'the ROM is full'
        rom[at:at + len(d)] = d
        pos += len(d)
        return BASE + at

    with tempfile.TemporaryDirectory() as tmp:
        for cpu in (1, 2):
            for mb in (2, 4, 8):
                for seed in SEEDS:
                    segs, romc, start, fill, win, c = program(tmp, seed, mb, cpu == 2, BASE + pos)
                    cop = cop or c
                    put(romc)
                    key = cpu << 8 | mb
                    e = [seed, want.get((key, seed), 0), *start, len(segs)]
                    for to, d in segs: e += [to, put(d), len(d) // 4]
                    e += [len(fill)] + [x for f0, f1 in fill for x in (f0, (f1 - f0) // 4)] + [len(win)] + win
                    table += [key, len(e) * 4] + e
        scr = 0x1000
        regs = [0x1fc, 0, 0x100, 0x1200, 0x102, 0, 0x104, 0x24, 0x106, 0xc00, 0x108, 0, 0x10a, 0, 0x08e, 0x2c81,
                0x090, 0xf4c1, 0x092, 0x38, 0x094, 0xd0, 0x0e0, 0, 0x0e2, scr]
        with open(os.path.join(HERE, 'monitor.s')) as f: asm = f.read()
        asm += 'copper:' + ''.join(f'\t.word {x:#x}\n' for x in regs + cop)
        asm += 'font:' + ''.join('\t.byte ' + ','.join(str(sum((int(FONT[c][2*x:2*x+2], 16) >> y & 1) << (6 - x) for x in range(5))
                                 if c in FONT else 0) for y in range(8)) + '\n' for c in map(chr, range(32, 96)))
        asm += '\t.balign 4\nprogs:' + ''.join(f'\t.long {x:#x}\n' for x in table + [0])
        n = 0x4000 if a.quick else SIZE
        d, sym = link(tmp, asm, {'.mon': BASE}, [f'--defsym={k}={v}' for k, v in
                      dict(QUICK=int(a.quick), ROMSIZE=n, COUNT=15 if a.quick else 255, REPEAT=2 if a.quick else 40).items()])
    assert len(d['.mon']) <= PROGS, 'the monitor is too long'
    rom[:len(d['.mon'])] = d['.mon']
    total = sum(struct.unpack(f'>{n // 4}I', rom[:n])) & 0xFFFFFFFF
    rom[8:12] = struct.pack('>I', -total & 0xFFFFFFFF)
    with open(a.out, 'wb') as f: f.write(rom)
    missing = sum(1 for cpu in (1, 2) for mb in (2, 4, 8) for s in SEEDS if (cpu << 8 | mb, s) not in want)
    print(f'{a.out}: monitor {len(d[".mon"])} bytes, {pos - PROGS} bytes of programs' + (f', {missing} results missing' if missing else ''))


main()
