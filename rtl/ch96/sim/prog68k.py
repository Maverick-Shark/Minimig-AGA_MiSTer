#!/usr/bin/env python3
"""68020/68030 test programs for stress/ (CPU, caches and Fast RAM) and system/ (the whole core).

  prog68k.py random     OUT [--seed N] [--mb 2|4|8] [--cpu 020|030] [--system]
  prog68k.py smc-chip   OUT [--cpu ...]      rewrite a routine in Chip RAM, clear the cache, call it
  prog68k.py smc-fast   OUT [--cpu ...]      the same in Fast RAM
  prog68k.py disk-read  OUT [--kinds l,w,r,q] [--cpu ...]
  prog68k.py disk-write OUT [--kinds l,w,r,q] [--cpu ...]
  prog68k.py hdf        OUT                  the disk image of the two disk programs

Every program writes OUT.chip (Chip RAM from 0), OUT.rom ($F80000) and OUT.fast (Fast RAM from
$200000). It writes $DFF180 after each complete pass and $DFF182 when it finds an error.
Needs the GNU binutils for m68k (Debian and Ubuntu: binutils-m68k-linux-gnu).
"""
import argparse, os, random, struct, subprocess

TOOLS = os.environ.get('M68K', 'm68k-linux-gnu-')


def build(out, asm, fastb=0x2F0000, reset=True, copper=True):
    """Assemble ASM and cut it into the three images. The ROM starts with the reset vectors if RESET."""
    with open(out + '.s', 'w') as f:
        f.write(asm)
    with open(out + '.ld', 'w') as f:
        f.write('SECTIONS { .vectors 0 : { *(.vectors) } .chipc 0x20000 : { *(.chipc) } .copl 0x54000 : { *(.copl) } '
                f'.fasta 0x210000 : {{ *(.fasta) }} .fastb {fastb:#x} : {{ *(.fastb) }} .romc 0xF80010 : {{ *(.romc) }} }}')
    subprocess.check_call([TOOLS + 'as', '-m68030', '-o', out + '.o', out + '.s'])
    subprocess.check_call([TOOLS + 'ld', '-T', out + '.ld', '-e', 'boot', '-o', out + '.elf', out + '.o'],
                          stderr=subprocess.DEVNULL)

    def cut(sections, start, name):
        subprocess.check_call([TOOLS + 'objcopy', '-O', 'binary', '--gap-fill', '0x4e'] +
                              [x for s in sections for x in ('-j', s)] + [out + '.elf', out + '.tmp'])
        with open(out + '.tmp', 'rb') as f:
            data = f.read()
        os.remove(out + '.tmp')
        data = b'\x4e\x71' * (start // 2) + data + b'\0' * (len(data) & 1)
        if name == '.rom' and reset:
            sym = subprocess.check_output([TOOLS + 'nm', out + '.elf'], text=True).splitlines()
            boot = next(int(l.split()[0], 16) for l in sym if l.endswith(' boot'))
            data = struct.pack('>II', 0x1FF00, boot) + data[8:]
        with open(out + name, 'wb') as f:
            f.write(data)

    cut(['.vectors', '.chipc'] + (['.copl'] if copper else []), 0, '.chip')
    cut(['.romc'], 0x10, '.rom')
    cut(['.fasta', '.fastb'], 0x10000, '.fast')
    for ext in ('.o', '.elf', '.ld'):
        os.remove(out + ext)


def vectors(irq=True):
    """The vector table, and handlers that report the exception number at $DFF182 for ever."""
    auto = range(25, 32) if irq else ()
    table = ['\t.long 0x1FF00, boot'] + ['\t.long irq' if i in auto else f'\t.long trp{i}' for i in range(2, 64)]
    traps = [f'trp{i}:\tmove.w #{i},0xdff182\n\tbra trp{i}' for i in range(2, 64) if i not in auto]
    return '\n'.join(table), '\n'.join(traps)


# ---------------------------------------------------------------------------- random programs
def gen_random(out, seed, mb, c030, system, parts=False):
    """Code in Fast RAM, Chip RAM and ROM. The data windows share cache sets, touch the ends of the
    board and cross $7FFFFF/$800000. SYSTEM adds bitplane and sprite DMA, and blits from the copper.
    PARTS returns the pieces for board/boardtest.py and writes nothing."""
    R = random.Random(seed * 1000 + mb)
    top = 0x200000 + (mb << 20)
    W = []                                          # data windows, 128 bytes each
    base = 0x230000 + R.randrange(0, 256) * 8
    for k in range(4):
        W.append(base + k * 0x800)                  # the same cache sets, four tags
    W.append(top - 0x100)
    W.append(0x200000 + 0x40)
    if mb == 8: W += [0x800000 - 0x40, 0x7FF000 + (base & 0x7F8)]
    if mb >= 4: W += [0x400000 - 0x40]
    W += [0x40000 + (base & 0x7F8), 0x52000]        # Chip RAM
    W += [0x232000 + R.randrange(0, 64) * 8]
    L = []
    SZ = ['b', 'w', 'l', 'l']
    CC = [0x1, 0x101, 0x3111, 0x9, 0x909] if c030 else [1, 1, 9]

    def e(s): L.append('\t' + s)

    def off(sz, odd=False):
        o = R.randrange(0, 120)
        if sz == 'b': return o
        return (o | 1) if (odd and R.random() < .12) else (o & ~1) if R.random() < .5 else (o & ~3)

    def ea(sz):
        a = R.randrange(0, 5)
        return f'{off(sz, True)}(%a{a})'

    def ptrs():
        for a in range(5): e(f'lea {R.choice(W)},%a{a}')

    def one():
        r = R.random(); s = R.choice(SZ); d = R.randrange(0, 7); f = R.randrange(0, 7)
        if r < .20: e(f'move.{s} {ea(s)},%d{d}')
        elif r < .40: e(f'move.{s} %d{d},{ea(s)}')
        elif r < .52: e(f'move.{s} {ea(s)},{ea(s)}')
        elif r < .58: e(f'{R.choice(["addq","subq"])}.{s} #{R.randrange(1,9)},{ea(s)}')
        elif r < .61: e(f'{R.choice(["not","neg","clr","tst"])}.{s} {ea(s)}')
        elif r < .66: e(f'{R.choice(["add","sub","and","or"])}.{s} {ea(s)},%d{d}')
        elif r < .70: e(f'{R.choice(["add","sub","and","or","eor"])}.{s} %d{d},{ea(s)}')
        elif r < .74:
            regs = '/'.join(f'%d{i}' for i in sorted(R.sample(range(7), R.randrange(2, 7))))
            o = off('l') & ~3 if R.random() < .7 else off('w')
            a = R.randrange(0, 5)
            o = min(o, 96)
            if R.random() < .5: e(f'movem.l {regs},{o}(%a{a})')
            else: e(f'movem.l {o}(%a{a}),{regs}')
        elif r < .77: e(f'{R.choice(["lsl","lsr","rol","asr"])}.l #{R.randrange(1,9)},%d{d}')
        elif r < .79: e(f'{R.choice(["mulu","muls"])}.w %d{f},%d{d}')
        elif r < .81: e(f'bfins %d{d},{ea("b")}{{#{R.randrange(0,24)}:#{R.randrange(1,33)}}}')
        elif r < .83: e(f'bfextu {ea("b")}{{#{R.randrange(0,24)}:#{R.randrange(1,33)}}},%d{d}')
        elif r < .86: e('nop')
        elif r < .89: e(f'move.l %d{d},-(%sp)'); one(); e(f'move.l (%sp)+,%d{f}')
        elif r < .91: e(f'pea {ea("b")}'); e(f'move.l (%sp)+,%d{d}')
        elif r < .93:
            e(f'link %a5,#-{R.randrange(1,8)*4}'); one()
            e(f'move.l %d{d},-4(%a5)'); e(f'move.l -4(%a5),%d{f}'); e('unlk %a5')
        elif r < .95:
            lab = f'.Lx{len(L)}'
            e(f'{R.choice(["beq","bne","bcc","bmi","bra"])}.s {lab}'); one(); L.append(lab + ':')
        elif r < .97: e(f'move.l #{R.getrandbits(32)},{ea("l")}')
        elif r < .985: e(f'cas.l %d{d},%d{f},{off("l")&~3}(%a{R.randrange(5)})')
        else: e(f'tas {ea("b")}')

    def loop():
        k = R.randrange(4); n = R.randrange(2, 28); lab = f'.Ll{len(L)}'
        s = R.choice(['w', 'l', 'l', 'b'])
        src, dst = R.sample(W, 2)
        if k == 0:                                  # copy upwards
            e(f'lea {src},%a0'); e(f'lea {dst},%a1'); e(f'moveq #{n},%d7')
            L.append(lab + ':'); e(f'move.{s} (%a0)+,(%a1)+'); e(f'dbra %d7,{lab}')
        elif k == 1:                                # copy downwards
            e(f'lea {src}+124,%a0'); e(f'lea {dst}+124,%a1'); e(f'moveq #{n},%d7')
            L.append(lab + ':'); e(f'move.{s} -(%a0),-(%a1)'); e(f'dbra %d7,{lab}')
        elif k == 2:                                # a checksum over a longer stretch
            e(f'lea {src & ~0x7FF if src > 0x200800 else src},%a0'); e(f'move.w #{R.randrange(20,120)},%d7')
            L.append(lab + ':'); e('add.l (%a0)+,%d0'); e(f'dbra %d7,{lab}')
        else:                                       # fill, then read back
            e(f'lea {dst},%a1'); e(f'moveq #{n},%d7')
            L.append(lab + ':'); e(f'move.{s} %d1,(%a1)+'); e('add.l %d7,%d1'); e(f'dbra %d7,{lab}')
            e(f'lea {dst},%a1'); e(f'moveq #{n},%d7')
            L.append(lab + 'b:'); e(f'add.{s} (%a1)+,%d2'); e(f'dbra %d7,{lab}b')

    smcn = 0

    def smc():
        """Write a small routine, clear the caches as AmigaOS does, run it and check what it returned."""
        nonlocal smcn
        smcn += 1
        v = R.randrange(1, 127)
        a = R.choice([0x2A0000, 0x2A0004, 0x2A0006, 0x2A0802, 0x60000, 0x60006, top - 0x80]) + R.randrange(4) * 0x20
        e(f'lea {a},%a0')
        if R.random() < .5:
            e(f'move.l #{(0x7000|v)<<16|0x4E71},(%a0)+'); e('move.w #0x4e75,(%a0)+')
        else:
            e(f'move.w #{0x7000|v},(%a0)+'); e('move.l #0x4e714e75,(%a0)+')
        if R.random() < .3:                         # a store while the cache is off
            e('movec %cacr,%d3'); e('moveq #0,%d2'); e('movec %d2,%cacr')
            e(f'move.w #{0x7000|v},{a}'); e('movec %d3,%cacr')
        e('movec %cacr,%d3'); e(f'or.l #{0x808 if c030 else 8},%d3'); e('movec %d3,%cacr')
        e('moveq #0,%d0'); e(f'jsr {a}')
        e(f'cmp.l #{v},%d0'); e(f'beq.s .Lk{smcn}'); e(f'move.w #{0x100+smcn%256},0xdff182'); L.append(f'.Lk{smcn}:')

    def cacr():
        e('movec %cacr,%d3'); e(f'move.l #{R.choice([0, 0, 1, 0x100] if c030 else [0, 0, 1])},%d2'); e('movec %d2,%cacr')
        for _ in range(R.randrange(4, 14)): one()
        e(f'move.l #{R.choice(CC)},%d2'); e('movec %d2,%cacr')

    blocks = []
    for b in range(26):
        L.append(f'\t.section {R.choice([".fasta", ".fasta", ".fastb", ".fastb", ".chipc", ".romc"])},"ax"')
        L.append('\t.balign 2')
        if R.random() < .5: e('nop')
        L.append(f'blk{b}:'); blocks.append(b); ptrs()
        k = R.random()
        if k < .55:
            e(f'move.w #{R.randrange(1, 5)},-(%sp)'); L.append(f'.Lb{b}:')
            for _ in range(R.randrange(12, 60)): one()
            e('subq.w #1,(%sp)'); e(f'bne.w .Lb{b}'); e('addq.l #2,%sp')
        elif k < .75:
            for _ in range(R.randrange(2, 6)): loop()
        elif k < .88:
            for _ in range(R.randrange(1, 4)): smc()
            ptrs()
        else: cacr()
        e('rts')
    order = [R.choice(blocks) for _ in range(60)] + blocks
    R.shuffle(order)

    dma = ''
    if system:
        # fetches at the edges of what the chipset allows: 8 planes, AGA 4x fetches, superhires, sprites
        bpl = R.choice([(0x0201 | 0x8000, 0), (0x8201 | 0x7000, 3), (0x0211, 3), (0x5200, 1), (0x0211, 0),
                        (0x8211, 3), (0xC201, 3), (0x4200, 0)])
        regs = [('096', 0x7fff), ('09a', 0x7fff), ('09c', 0x7fff), ('1fc', bpl[1] | R.choice([0, 0xc])), ('100', bpl[0]),
                ('102', 0), ('104', 0x24), ('106', 0xc00), ('108', 0), ('10a', 0), ('08e', 0x1a81), ('090', 0x37c1),
                ('092', 0x38), ('094', 0xd0), ('0a4', 0x1000), ('0a6', 124 if R.random() < .5 else 400), ('0a8', 0),
                ('0b4', 0x800), ('0b6', 200), ('0b8', 0)]
        dma = '\tmove.b #3,0xbfe201\n\tmove.b #2,0xbfe001\n' + ''.join(f'\tmove.w #{v},0xdff{a}\n' for a, v in regs)
        dma += ''.join(f'\tmove.l #{0x100000 + i*0x4000 + 8*R.randrange(64):#x},0xdff{0xe0+4*i:03x}\n' for i in range(8))
        dma += ''.join(f'\tmove.l #{0x130000 + i*0x400:#x},0xdff{0x120+4*i:03x}\n' for i in range(8))
        dma += ''.join(f'\tmove.l #{0x138000 + i*0x1000:#x},0xdff{a}\n' for i, a in enumerate(['0a0', '0b0', '0c0', '0d0']))
        dma += '\tmove.w #2,0xdff02e\n\tmove.l #0x54000,0xdff080\n\tmove.w #0x83ef,0xdff096\n\tmove.w #0,0xdff088\n\tmove.w #0xc0f0,0xdff09a\n'
        # the copper starts a blit into $140000-$17FFFF every few lines and asks for an interrupt now and then
        cop = []; ln = 0; k = 0; st = 0
        while ln < 300:
            if ln == 256 or (ln > 256 and ln - st < 256 <= ln): cop += [0xffdf, 0xfffe]
            cop += [((ln & 255) << 8) | 1 | (R.randrange(0x20, 0xd0) & 0xfe), 0xfffe]
            use = R.choice([0x9f0, 0x100, 0xbfa, 0x1f0, 0xdfc, 0xfca]); h, w = R.randrange(1, 12), R.randrange(1, 24)
            cop += [0x040, use, 0x042, 0, 0x044, 0xffff, 0x046, 0xffff, 0x048, 0x14, 0x04a, R.randrange(0, 0xf000) & ~1,
                    0x04c, 0x14, 0x04e, R.randrange(0, 0xf000) & ~1, 0x050, 0x15, 0x052, R.randrange(0, 0xf000) & ~1,
                    0x054, 0x16, 0x056, R.randrange(0, 0xf000) & ~1, 0x058, (h << 6) | w]
            if k % 5 == 2: cop += [0x09c, 0x8010]
            st = R.choice([1, 2, 3, 5]); ln += st; k += 1
        cop += [0xffff, 0xfffe]
        L.append('\t.section .copl,"a"\n' + ''.join(f'\t.word {x:#x}\n' for x in cop))

    vec, traps = vectors()
    calls = '\n'.join(f'\tjsr blk{b}' for b in order)
    code = '\n'.join(L)
    irq = f'''irq:	movem.l %d0-%d3/%a0-%a1,-(%sp)
	lea {W[0]},%a0
	addq.l #1,{base+0x3000}
	move.l (%a0),%d0
	add.l %d0,{base+0x3004}
	lea {base+0x3010},%a1
	moveq #6,%d2
.Li:	move.l (%a1),%d3
	add.l %d2,%d3
	move.l %d3,(%a1)+
	dbra %d2,.Li
	move.w #0x7fff,0xdff09c
	movem.l (%sp)+,%d0-%d3/%a0-%a1
	rte'''
    fastb = 0x212000 + (base & 0x7F8) + 0x4000
    if parts: return dict(code=code, calls=calls, irq=irq, W=W, stack=base + 0x2800, fastb=fastb, cop=cop if system else [])
    asm = f'''	.section .vectors,"ax"
{vec}
	.section .romc,"ax"
boot:	move.w #0x2700,%sr
{dma}	move.b #0x20,0xe80048
	move.l #{0x909 if c030 else 9},%d0
	movec %d0,%cacr
	lea {base+0x2800},%sp
	jmp main
{traps}
	.section .fasta,"ax"
main:	move.w #0x2000,%sr
	moveq #1,%d0
	moveq #3,%d1
.Lm:
{calls}
	move.w #1,0xdff180
	bra .Lm
	.section .fastb,"ax"
{irq}
{code}
'''
    build(out, asm, fastb=fastb, reset=system, copper=system)


# ---------------------------------------------------------------------------- self-modifying code
def gen_smc(out, c030, area):
    """Change a small routine, clear the instruction cache as CacheClearU() does, call the routine."""
    vec, traps = vectors(irq=False)
    asm = f'''	.section .vectors,"ax"
{vec}
	.section .copl,"a"
	.word 0xffff,0xfffe
	.section .romc,"ax"
boot:	move.w #0x2700,%sr
	move.b #3,0xbfe201
	move.b #2,0xbfe001
	move.b #0x20,0xe80048
	move.l #{0x909 if c030 else 9},%d0
	movec %d0,%cacr
	lea 0x238000,%sp
	jmp main
{traps}
	.section {'.chipc' if area == 'chip' else '.fasta'},"ax"
	.balign 4
main:	moveq #0,%d4
.Lm:	moveq #63,%d7
.Ll:	lea {0x28000 if area == 'chip' else 0x218000:#x},%a0
	addq.l #1,%d4
	move.l %d4,%d5
	and.l #0x7f,%d5
	move.w %d5,%d0
	or.w #0x7000,%d0
	move.w %d0,(%a0)
	move.w #0x4e75,2(%a0)
	movec %cacr,%d1
	or.w #{0x0808 if c030 else 0x08},%d1
	movec %d1,%cacr
	moveq #0,%d0
	jsr (%a0)
	cmp.l %d5,%d0
	beq.s .Lo
	move.w #0xe5,0xdff182
.Lo:	dbra %d7,.Ll
	move.w #1,0xdff180
	bra.s .Lm
'''
    build(out, asm)


# ---------------------------------------------------------------------------- hard disk
# How one block of 256 words is moved. The register at $DA2000 is read or written by
#   l  a run of MOVE.L with memory on the other side        w  the same with MOVE.W
#   r  eight MOVE.L in a row to or from registers           q  four MOVE.W in a row to or from registers
# In r and q nothing separates one disk access from the next.
def rep(n, body): return f'\t.rept {n}\n{body}\t.endr\n'


READ = {
    'l': rep(16, '\tmove.l (%a0),(%a1)+\n'),
    'w': rep(32, '\tmove.w (%a0),(%a1)+\n'),
    'r': rep(2, ''.join(f'\tmove.l (%a0),%{x}\n' for x in ('d0', 'd1', 'd2', 'd3', 'a2', 'a3', 'a4', 'a5')) +
             '\tmovem.l %d0-%d3/%a2-%a5,(%a1)\n\tlea 32(%a1),%a1\n'),
    'q': rep(4, ''.join(f'\tmove.w (%a0),%d{i}\n' for i in range(4)) + ''.join(f'\tmove.w %d{i},(%a1)+\n' for i in range(4)) +
             '\tmove.l (%a0),(%a1)+\n' * 2),
}
WRITE = {
    'l': rep(16, '\tmove.l (%a1)+,(%a0)\n'),
    'w': rep(32, '\tmove.w (%a1)+,(%a0)\n'),
    'r': rep(2, '\tmovem.l (%a1)+,%d0-%d3/%a2-%a5\n' +
             ''.join(f'\tmove.l %{x},(%a0)\n' for x in ('d0', 'd1', 'd2', 'd3', 'a2', 'a3', 'a4', 'a5'))),
    'q': rep(8, ''.join(f'\tmove.w (%a1)+,%d{i}\n' for i in range(4)) + ''.join(f'\tmove.w %d{i},(%a0)\n' for i in range(4))),
}


def transfer(lab, op, cnt, lba, multi, body):
    """An ATA PIO command for CNT sectors, polled, four sectors per DRQ if MULTI. A1 is the buffer."""
    return f'''	lea 0xda2000,%a0
	move.b #{cnt},0x8(%a0)
	move.b #{lba&255},0xc(%a0)
	move.b #{lba>>8&255},0x10(%a0)
	move.b #{lba>>16&255},0x14(%a0)
	move.b #0xe0,0x18(%a0)
	move.b #{op},0x1c(%a0)
	move.w #{cnt},%d6
.Lb{lab}:	tst.b 0xda3018
	move.b 0x1c(%a0),%d0
	bmi.s .Lb{lab}
	btst #3,%d0
	beq.s .Lb{lab}
	btst #0,%d0
	beq.s .Lg{lab}
	move.w #0xe1,0xdff182
.Lg{lab}:	move.w #{4 if multi else 1},%d5
	cmp.w %d5,%d6
	bge.s .Lh{lab}
	move.w %d6,%d5
.Lh{lab}:	sub.w %d5,%d6
.Ls{lab}:	moveq #7,%d7
.Lr{lab}:
{body}	dbra %d7,.Lr{lab}
	subq.w #1,%d5
	bne.w .Ls{lab}
	tst.w %d6
	bne.w .Lb{lab}
.Le{lab}:	move.b 0x1c(%a0),%d0
	bmi.s .Le{lab}
	btst #3,%d0
	beq.s .Lk{lab}
	move.w #0xe2,0xdff182
.Lk{lab}:
'''


def gen_disk(out, c030, kinds, write):
    """Transfers from Fast RAM, ROM and Chip RAM code at full CPU speed, with 8 planes of AGA fetches on.
    Every word is compared: reads with the pattern of the image, writes with what is read back."""
    R = random.Random(9 if write else 5)
    tests = []
    for sec in ('.fasta', '.romc', '.chipc'):
        for kind in kinds:
            for multi in (0, 1):
                n = len(tests) + 1
                cnt = R.choice([4, 8, 9]) if multi else R.choice([1, 2, 3])
                lba = R.randrange(100, 3000)
                buf = R.choice([0x230000, 0x231002, 0x60000] if write else
                               [0x230000, 0x232002, 0x240000, 0x60000] if sec != '.chipc' else [0x230000, 0x232000])
                if kind == 'r': buf &= ~3
                if write:
                    t = f'''t{n}:	lea {buf:#x},%a1
	move.w #{cnt*256-1},%d7
	addi.w #0x1357,seed
	move.w seed,%d2
.Lf{n}:	move.w %d2,(%a1)+
	mulu.w #0x6255,%d2
	addi.w #0x3619,%d2
	dbra %d7,.Lf{n}
	lea {buf:#x},%a1
''' + transfer(f'w{n}', 0xc5 if multi else 0x30, cnt, lba, multi, WRITE[kind]) + '\tlea 0x238800,%a1\n' + \
                        transfer(f'r{n}', 0xc4 if multi else 0x20, cnt, lba, multi, READ['l']) + f'''	lea 0x238800,%a1
	move.w seed,%d2
	move.w #{cnt*256-1},%d7
.Lc{n}:	move.w (%a1)+,%d3
	cmp.w %d2,%d3
	beq.s .Lo{n}
	move.w #0xe3,0xdff182
	move.w %d3,0xdff182
	move.w %d2,0xdff182
.Lo{n}:	mulu.w #0x6255,%d2
	addi.w #0x3619,%d2
	dbra %d7,.Lc{n}
	rts
'''
                else:
                    t = f't{n}:	lea {buf:#x},%a1\n' + transfer(n, 0xc4 if multi else 0x20, cnt, lba, multi, READ[kind]) + \
                        f'\tlea {buf:#x},%a1\n\tmove.l #{lba},%d1\n\tmove.w #{cnt-1},%d6\n\tjsr check\n\trts\n'
                tests.append(f'\t.section {sec},"ax"\n\t.balign 4\n{t}')
    vec, traps = vectors()
    dma = '\tmove.b #3,0xbfe201\n\tmove.b #2,0xbfe001\n'
    for a, v in [('096', 0x7fff), ('09a', 0x7fff), ('09c', 0x7fff), ('1fc', 3), ('100', 0x0211), ('102', 0), ('104', 0x24),
                 ('106', 0xc00), ('108', 0), ('10a', 0), ('08e', 0x1a81), ('090', 0x37c1), ('092', 0x38), ('094', 0xd0)]:
        dma += f'\tmove.w #{v},0xdff{a}\n'
    dma += ''.join(f'\tmove.l #{0x100000+i*0x4000:#x},0xdff{0xe0+4*i:03x}\n' for i in range(8)) + '\tmove.w #0x8380,0xdff096\n'
    calls = ''.join(f'\tjsr t{i+1}\n' for i in range(len(tests)))
    asm = f'''	.section .vectors,"ax"
{vec}
	.section .copl,"a"
	.word 0xffff,0xfffe
	.section .romc,"ax"
boot:	move.w #0x2700,%sr
{dma}	move.b #0x20,0xe80048
	move.l #{0x909 if c030 else 9},%d0
	movec %d0,%cacr
	lea 0x23f000,%sp
	jmp main
{traps}
irq:	move.w #0x7fff,0xdff09c
	rte
	.section .fasta,"ax"
	.balign 4
seed:	.word 0x1234,0
main:	lea 0xda2000,%a0
.L0:	move.b 0x1c(%a0),%d0
	bmi.s .L0
	move.b #4,0x8(%a0)
	move.b #0xe0,0x18(%a0)
	move.b #0xc6,0x1c(%a0)
.L1:	move.b 0x1c(%a0),%d0
	bmi.s .L1
.Lm:
{calls}	move.w #1,0xdff180
	bra .Lm
| a1 buffer, d1 first sector, d6 sectors-1
check:	move.l %d1,%d2
	mulu.w #0x0107,%d2
	move.w #255,%d7
.Lc:	move.w %d2,%d3
	eor.w #0x5aa5,%d3
	cmp.w (%a1)+,%d3
	beq.s .Lo
	move.w #0xe3,0xdff182
	move.w -2(%a1),0xdff182
	move.w %d3,0xdff182
.Lo:	add.w #0x0355,%d2
	dbra %d7,.Lc
	addq.l #1,%d1
	dbra %d6,check
	rts
''' + ''.join(tests)
    build(out, asm)


def gen_hdf(out, sectors=4096):
    """Word i of sector s is (s*$107 + i*$355) xor $5AA5. The bench wants an RDB with a geometry in sector 0."""
    b = bytearray()
    for s in range(sectors):
        b += b''.join(struct.pack('>H', ((s * 0x0107 + i * 0x0355) ^ 0x5AA5) & 0xFFFF) for i in range(256))
    b[0:4] = b'RDSK'
    b[68:76] = struct.pack('>II', 32, 4)            # sectors per track, heads
    with open(out, 'wb') as f:
        f.write(b)


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('kind', choices=['random', 'smc-chip', 'smc-fast', 'disk-read', 'disk-write', 'hdf'])
    p.add_argument('out')
    p.add_argument('--seed', type=int, default=1)
    p.add_argument('--mb', type=int, default=8, choices=[2, 4, 8])
    p.add_argument('--cpu', default='020', choices=['020', '030'])
    p.add_argument('--system', action='store_true')
    p.add_argument('--kinds', default='l,w,r,q')
    a = p.parse_args()
    c030 = a.cpu == '030'
    if a.kind == 'random': gen_random(a.out, a.seed, a.mb, c030, a.system)
    elif a.kind.startswith('smc'): gen_smc(a.out, c030, a.kind[4:])
    elif a.kind.startswith('disk'): gen_disk(a.out, c030, a.kinds.split(','), a.kind == 'disk-write')
    else: gen_hdf(a.out)
