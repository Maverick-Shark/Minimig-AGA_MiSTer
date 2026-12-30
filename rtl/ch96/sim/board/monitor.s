| A Kickstart replacement that tests the CPU caches, Fast RAM, Chip RAM and the ROM on the board itself.
| boardtest.py adds the font, the copper list and the random programs. Up to CPUTYPE this is 68000 code.

	.equ	SCR,    0x1000		| 40 x 25 characters in one bitplane
	.equ	COPL,   0x4000		| the copper list
	.equ	STK,    0x8000
	.equ	errs,   0x600		| all errors since the start
	.equ	passes, 0x604
	.equ	cputype,0x608		| 0 68000, 1 68020, 2 68030
	.equ	fasttop,0x60c		| the end of Fast RAM, 0 without
	.equ	key,    0x610		| cputype << 8 | MB of Fast RAM
	.equ	cacron, 0x614		| CACR with the caches on
	.equ	cacrclr,0x618		| the bits that clear the instruction cache
	.equ	patt,   0x61c		| changes with every pass
	.equ	tnow,   0x620		| the test that runs
	.equ	e_n,    0x624		| its errors, and the first of them
	.equ	e_at,   0x628
	.equ	e_want, 0x62c
	.equ	e_got,  0x630
	.equ	monsp,  0x634
	.equ	p_ent,  0x638		| random programs: the entry, what follows its segments, repetitions, the next entry
	.equ	p_reg,  0x63c
	.equ	p_rep,  0x640
	.equ	p_next, 0x644
	.equ	p_main, 0x648
	.equ	regs,   0x680		| 15 longs
	.equ	zeros,  0x6c0		| 15 longs, always 0
	.equ	tcnt,   0x700		| errors of each test
	.equ	errv,   0x7f0		| the random programs report their own check here

	.section .mon,"ax"
	.long	STK, boot
sumfix:	.long	0			| makes the sum of the ROM 0
	.balign	16
stubs:	.rept	64
	bsr.w	exc
	.endr

boot:	move.w	#0x2700,%sr
	move.b	#3,0xbfe201
	move.b	#2,0xbfe001		| Chip RAM instead of the ROM at address 0
	move.w	#0x7fff,%d0
	move.w	%d0,0xdff09a
	move.w	%d0,0xdff09c
	move.w	%d0,0xdff096
	lea	STK,%sp
	sub.l	%a0,%a0			| the vectors
	lea	stubs,%a1
	moveq	#63,%d0
1:	move.l	%a1,(%a0)+
	addq.l	#4,%a1
	dbra	%d0,1b

	| which CPU: the 68000 has no CACR, the 68020 no bit 8 in it
	move.l	#1f,0x10
	moveq	#0,%d7
	move.l	#0x101,%d0
	movec	%d0,%cacr
	moveq	#1,%d7
	movec	%cacr,%d0
	btst	#8,%d0
	beq.s	1f
	moveq	#2,%d7
1:	lea	STK,%sp
	move.l	#stubs+16,0x10

	moveq	#0,%d0			| clear the variables and the screen
	moveq	#0,%d1
	moveq	#0,%d2
	moveq	#0,%d3
	lea	0x400,%a0
	move.w	#(0x3000-0x400)/16-1,%d4
1:	movem.l	%d0-%d3,(%a0)
	lea	16(%a0),%a0
	dbra	%d4,1b
	lea	copper,%a0
	lea	COPL,%a1
1:	move.l	(%a0)+,%d0
	move.l	%d0,(%a1)+
	cmp.l	#0xfffffffe,%d0
	bne.s	1b
	move.w	#0x004,0xdff180
	move.w	#0xfff,0xdff182
	move.w	#2,0xdff02e		| the copper may start the blitter
	move.l	#COPL,0xdff080
	move.w	%d0,0xdff088
	move.w	#0x83c0,0xdff096
	lea	s_title,%a0
	bsr	puts

	move.l	%d7,cputype
	lea	s_cpu0,%a0
	tst.l	%d7
	beq.s	2f
	lea	s_cpu1,%a0
	move.l	#0x1,cacron
	move.l	#0x8,cacrclr
	cmp.l	#1,%d7
	beq.s	2f
	lea	s_cpu2,%a0
	move.l	#0x3111,cacron
	move.l	#0x808,cacrclr
2:	bsr	puts
	bsr	cacheon

	| Fast RAM is the first board of the chain when there is any
	moveq	#0,%d2			| MB
	move.b	0xe80000,%d0
	and.b	#0xf0,%d0
	cmp.b	#0xe0,%d0
	bne.s	3f
	moveq	#8,%d2
	move.b	0xe80002,%d0
	and.b	#0x70,%d0
	beq.s	2f
	moveq	#4,%d2
	cmp.b	#0x70,%d0
	beq.s	2f
	moveq	#2,%d2
2:	move.b	#0x20,0xe80048
	move.l	%d2,%d0
	swap	%d0
	lsl.l	#4,%d0
	add.l	#0x200000,%d0
	move.l	%d0,fasttop
3:	lea	s_fast,%a0
	bsr	puts
	move.l	%d2,%d0
	moveq	#1,%d1
	bsr	puthex
	lea	s_mb,%a0
	bsr	putstr
	move.l	cputype,%d0
	lsl.l	#8,%d0
	or.l	%d2,%d0
	move.l	%d0,key
	bsr	serhex

	| 2 MB of Chip RAM, or the ends of it are the same memory
	move.l	#0x12345678,0x1ffff0
	move.l	#0x9abcdef0,0x0ffff0
	cmp.l	#0x12345678,0x1ffff0
	beq.s	main
	lea	s_2mb,%a0
	bsr	puts
4:	bra.s	4b

| ---------------------------------------------------------------- all tests, for ever
main:	move.l	#0x13579bdf,patt
	clr.l	tnow
.Lt:	move.l	tnow,%d6
	lsl.l	#3,%d6
	lea	tests,%a2
	add.l	%d6,%a2
	move.l	(%a2)+,%d0
	beq	.Lpass
	move.l	(%a2),%a0
	bsr	puts			| its name
	lea	s_run,%a0
	bsr	putstr
	clr.l	e_n
	clr.l	e_at
	clr.l	e_want
	clr.l	e_got
	move.l	%d0,%a2
	jsr	(%a2)			| %d0 = 0 when the test does not apply
	move.l	%d0,%d5
	move.l	tnow,%d0
	bsr	serhex
	move.l	e_n,%d0
	bsr	serhex
	bsr	sernl
	move.l	tnow,%d6
	move.w	%d6,%d0
	add.w	%d0,%d0
	addq.w	#5,%d0
	moveq	#26,%d1
	bsr	at
	lea	s_none,%a0
	tst.l	%d5
	beq.s	.Lput
	lsl.l	#2,%d6
	lea	tcnt,%a2
	add.l	%d6,%a2
	move.l	e_n,%d0
	add.l	%d0,errs
	tst.l	(%a2)
	bne.s	1f			| only the first error of a test is shown
	tst.l	%d0
	beq.s	1f
	bsr	detail
1:	add.l	(%a2),%d0
	move.l	%d0,(%a2)
	bne.s	.Lbad
	lea	s_ok,%a0
.Lput:	bsr	putstr
	bra.s	.Lnext
.Lbad:	moveq	#8,%d1
	bsr	puthex
	bsr	colour
.Lnext:	addq.l	#1,tnow
	bra	.Lt

.Lpass:	addq.l	#1,passes
	add.l	#0x6b8b4567,patt
	lea	s_pass,%a0
	bsr	puts
	move.l	passes,%d0
	moveq	#8,%d1
	bsr	puthex
	lea	s_errs,%a0
	bsr	puts
	move.l	errs,%d0
	moveq	#8,%d1
	bsr	puthex
	bsr	colour
	lea	s_serp,%a0
	bsr	serstr
	move.l	passes,%d0
	bsr	serhex
	move.l	errs,%d0
	bsr	serhex
	bsr	sernl
	clr.l	tnow
	bra	.Lt

colour:	move.w	#0x040,0xdff180		| green, red after the first error
	tst.l	errs
	beq.s	1f
	move.w	#0x900,0xdff180
1:	rts

detail:	movem.l	%d0-%d1/%a0-%a1,-(%sp)
	move.w	tnow+2,%d0
	add.w	%d0,%d0
	addq.w	#6,%d0
	moveq	#2,%d1
	bsr	at
	lea	s_at,%a0
	bsr	putstr
	move.l	e_at,%d0
	moveq	#8,%d1
	bsr	puthex
	lea	s_want,%a0
	bsr	putstr
	move.l	e_want,%d0
	bsr	puthex
	lea	s_got,%a0
	bsr	putstr
	move.l	e_got,%d0
	bsr	puthex
	movem.l	(%sp)+,%d0-%d1/%a0-%a1
	rts

| ---------------------------------------------------------------- an exception nobody expects
exc:	move.w	#0x2700,%sr
	movem.l	%d0-%d7/%a0-%a6,regs
	move.l	(%sp)+,%d7
	sub.l	#stubs+4,%d7
	lsr.l	#2,%d7
	moveq	#0,%d6
	move.w	(%sp),%d6
	move.l	2(%sp),%d5
	lea	STK,%sp
	move.w	#0x7fff,0xdff09a
	move.w	#0x900,0xdff180
	lea	s_exc,%a0
	bsr	puts
	move.l	%d7,%d0
	moveq	#2,%d1
	bsr	puthex
	bsr	serhex
	lea	s_pc,%a0
	bsr	putstr
	move.l	%d5,%d0
	moveq	#8,%d1
	bsr	puthex
	bsr	serhex
	lea	s_sr,%a0
	bsr	putstr
	move.l	%d6,%d0
	moveq	#4,%d1
	bsr	puthex
	bsr	sernl
1:	bra.s	1b

| ---------------------------------------------------------------- the tests
none:	moveq	#0,%d0
	rts
done:	moveq	#1,%d0
	rts

| %a2 = where, %d0 = expected, %d2 = found
bad:	addq.l	#1,e_n
	cmp.l	#1,e_n
	bne.s	1f
	move.l	%a2,e_at
	move.l	%d0,e_want
	move.l	%d2,e_got
1:	rts

cacheon:
	tst.l	cputype
	beq.s	1f
	move.l	%d0,-(%sp)
	move.l	cacron,%d0
	or.l	cacrclr,%d0
	movec	%d0,%cacr
	move.l	(%sp)+,%d0
1:	rts

| the sum of the whole ROM
t_rom:	lea	0xf80000,%a2
	move.l	%a2,%a0
	moveq	#0,%d2
	move.w	#ROMSIZE/64-1,%d1
1:	.rept	16
	add.l	(%a0)+,%d2
	.endr
	dbra	%d1,1b
	moveq	#0,%d0
	cmp.l	%d0,%d2
	beq	done
	bsr	bad
	bra	done

| %a0 to %a1: fill, compare and store the complement, compare that downwards and by words
memtest:
	move.l	patt,%d0
	move.l	#0x9e3779b9,%d1
	move.l	%a0,%a2
1:	move.l	%d0,(%a2)+
	add.l	%d1,%d0
	move.l	%d0,(%a2)+
	add.l	%d1,%d0
	cmp.l	%a1,%a2
	bcs.s	1b
	move.l	%a0,%a2
	move.l	patt,%d0
2:	move.l	(%a2),%d2
	cmp.l	%d0,%d2
	beq.s	3f
	bsr	bad
3:	move.l	%d0,%d3
	not.l	%d3
	move.l	%d3,(%a2)+
	add.l	%d1,%d0
	cmp.l	%a1,%a2
	bcs.s	2b
	not.l	%d0
	addq.l	#1,%d0			| -value: count down with the complement
4:	add.l	%d1,%d0
	move.l	%d0,%d3
	subq.l	#1,%d3			| ~(value) = -value - 1
	move.w	-(%a2),%d2
	swap	%d2
	move.w	-(%a2),%d2
	swap	%d2
	cmp.l	%d3,%d2
	beq.s	5f
	exg	%d0,%d3
	bsr	bad
	exg	%d0,%d3
5:	cmp.l	%a0,%a2
	bhi.s	4b
	rts

t_fast:	tst.l	fasttop
	beq	none
	lea	0x200000,%a0
	.if	QUICK
	lea	0x200400,%a1
	bsr	memtest
	move.l	fasttop,%a0
	lea	-0x400(%a0),%a0
	.endif
	move.l	fasttop,%a1
	bsr	memtest
	bra	done

t_chip:	lea	0x80000,%a0
	.if	QUICK
	lea	0x80200,%a1
	.else
	lea	0x140000,%a1		| the copper's blits use the 256 KB from here
	.endif
	bsr	memtest
	lea	0x200000,%a1
	lea	0x180000,%a0
	.if	QUICK
	lea	0x1ffe00,%a0
	.endif
	bsr	memtest
	bra	done

| A store while the caches are off, to a line that they hold. AmigaOS programs do this when they switch the caches
t_off:	tst.l	cputype
	beq	none
	tst.l	fasttop
	beq	none
	move.w	#COUNT,%d7
	lea	0x240000,%a2
	move.l	patt,%d0
1:	move.l	(%a2),%d2
	move.l	(%a2),%d2
	moveq	#0,%d3
	movec	%d3,%cacr
	move.l	%d0,(%a2)
	move.l	cacron,%d3
	movec	%d3,%cacr
	move.l	(%a2),%d2
	cmp.l	%d0,%d2
	beq.s	2f
	bsr	bad
2:	add.l	#0x9e3779b9,%d0
	lea	0x208(%a2),%a2
	dbra	%d7,1b
	bra	done

| New code at an address that ran before, with the cache cleared as CacheClearU() does it
t_smcc:	lea	0x68000,%a2
	bra.s	smc
t_smcf:	tst.l	fasttop
	beq	none
	lea	0x218004,%a2
smc:	tst.l	cputype
	beq	none
	move.w	#COUNT,%d7
	moveq	#0,%d4
1:	addq.l	#1,%d4
	moveq	#0x7f,%d5
	and.l	%d4,%d5
	move.w	%d5,%d0
	or.w	#0x7000,%d0		| moveq #n,%d0
	move.w	%d0,(%a2)
	move.w	#0x4e75,2(%a2)		| rts
	movec	%cacr,%d1
	or.l	cacrclr,%d1
	movec	%d1,%cacr
	moveq	#-1,%d0
	jsr	(%a2)
	cmp.l	%d5,%d0
	beq.s	2f
	move.l	%d0,%d2
	move.l	%d5,%d0
	bsr	bad
2:	dbra	%d7,1b
	bra	done

| Random programs with their code and data in Fast RAM, Chip RAM and ROM, under interrupts. What they leave behind
| has to be what the simulation found. An entry: key, length, seed, result, start, interrupt handler, stack,
| segments (to, from, longs), areas to fill (start, longs), data windows of 128 bytes
t_rand:	tst.l	cputype
	beq	none
	tst.l	fasttop
	beq	none
	lea	progs,%a6
.Lprog:	move.l	(%a6)+,%d0
	beq	.Lend
	move.l	(%a6)+,%d1
	move.l	%a6,p_ent
	add.l	%d1,%a6
	move.l	%a6,p_next
	cmp.l	key,%d0
	bne.s	.Lprog
	move.l	p_ent,%a6
	move.l	8(%a6),p_main
	move.l	12(%a6),%d0		| the seven interrupt levels
	lea	0x64,%a0
	moveq	#6,%d1
1:	move.l	%d0,(%a0)+
	dbra	%d1,1b
	lea	20(%a6),%a6
	move.l	(%a6)+,%d7
2:	move.l	(%a6)+,%a1
	move.l	(%a6)+,%a0
	move.l	(%a6)+,%d0
3:	move.l	(%a0)+,(%a1)+
	subq.l	#1,%d0
	bne.s	3b
	subq.l	#1,%d7
	bne.s	2b
	move.l	%a6,p_reg
	move.l	#REPEAT,p_rep
.Lrep:	bsr	cacheon
	move.l	p_reg,%a6
	move.l	(%a6)+,%d7
4:	move.l	(%a6)+,%a1
	move.l	(%a6)+,%d0
5:	move.l	%a1,(%a1)+
	subq.l	#1,%d0
	bne.s	5b
	subq.l	#1,%d7
	bne.s	4b
	clr.w	errv
	move.w	#0x7fff,0xdff09c
	move.w	#0xc070,0xdff09a
	move.l	p_ent,%a6
	move.l	%sp,monsp
	move.l	16(%a6),%sp
	pea	.Lback
	move.l	p_main,-(%sp)
	movem.l	zeros,%d0-%d7/%a0-%a6
	rts
.Lback:	move.w	#0x2700,%sr
	movem.l	%d0-%d7,regs
	move.l	monsp,%sp
	move.w	#0x7fff,0xdff09a
	bsr	cacheon
	moveq	#0,%d2			| the result: registers and data windows
	lea	regs,%a0
	moveq	#7,%d1
6:	rol.l	#5,%d2
	add.l	(%a0)+,%d2
	dbra	%d1,6b
	move.l	p_reg,%a6
	move.l	(%a6)+,%d0
	lsl.l	#3,%d0
	add.l	%d0,%a6
	move.l	(%a6)+,%d7
7:	move.l	(%a6)+,%a0
	moveq	#31,%d1
8:	rol.l	#5,%d2
	add.l	(%a0)+,%d2
	dbra	%d1,8b
	subq.l	#1,%d7
	bne.s	7b
	move.l	p_ent,%a6
	move.l	(%a6)+,%a2		| the seed in place of an address
	move.l	(%a6),%d0
	lea	s_sers,%a0
	bsr	serstr
	bsr	sersig
	cmp.l	%d0,%d2
	beq.s	9f
	bsr	bad
9:	moveq	#0,%d2
	move.w	errv,%d2
	beq.s	9f
	moveq	#0,%d0
	bsr	bad
9:	subq.l	#1,p_rep
	bne	.Lrep
	move.l	p_next,%a6
	bra	.Lprog
.Lend:	lea	stubs+100,%a0
	lea	0x64,%a1
	moveq	#6,%d1
1:	move.l	%a0,(%a1)+
	addq.l	#4,%a0
	dbra	%d1,1b
	bra	done

| ---------------------------------------------------------------- the screen
| %a0 = row, column, text, 0
puts:	movem.l	%d0-%d1,-(%sp)
	moveq	#0,%d0
	moveq	#0,%d1
	move.b	(%a0)+,%d0
	move.b	(%a0)+,%d1
	bsr.s	at
	movem.l	(%sp)+,%d0-%d1
putstr:	move.l	%d0,-(%sp)		| at %a1
1:	moveq	#0,%d0
	move.b	(%a0)+,%d0
	beq.s	2f
	bsr.s	putc
	bra.s	1b
2:	move.l	(%sp)+,%d0
	rts
at:	and.l	#0xff,%d0		| row %d0, column %d1
	and.l	#0xff,%d1
	mulu.w	#320,%d0
	lea	SCR,%a1
	add.l	%d0,%a1
	add.l	%d1,%a1
	rts
putc:	movem.l	%d0/%a0,-(%sp)
	and.l	#0x7f,%d0
	sub.l	#32,%d0
	lsl.l	#3,%d0
	lea	font,%a0
	add.l	%d0,%a0
	move.b	(%a0)+,(%a1)
	move.b	(%a0)+,40(%a1)
	move.b	(%a0)+,80(%a1)
	move.b	(%a0)+,120(%a1)
	move.b	(%a0)+,160(%a1)
	move.b	(%a0)+,200(%a1)
	move.b	(%a0)+,240(%a1)
	move.b	(%a0)+,280(%a1)
	addq.l	#1,%a1
	movem.l	(%sp)+,%d0/%a0
	rts
puthex:	movem.l	%d0-%d3,-(%sp)		| %d0 with %d1 digits
	move.l	%d0,%d2
	move.w	%d1,%d3
	subq.w	#1,%d3
1:	bsr.s	digit
	bsr.s	putc
	dbra	%d3,1b
	movem.l	(%sp)+,%d0-%d3
	rts
digit:	move.w	%d3,%d0			| digit %d3 of %d2 as a character
	lsl.w	#2,%d0
	move.l	%d2,%d1
	lsr.l	%d0,%d1
	moveq	#15,%d0
	and.l	%d1,%d0
	add.b	#0x30,%d0
	cmp.b	#0x3a,%d0
	bcs.s	1f
	addq.b	#7,%d0
1:	rts

| the same on the serial port, for the simulation
serhex:	movem.l	%d0-%d3,-(%sp)
	move.l	%d0,%d2
	moveq	#7,%d3
1:	bsr.s	digit
	bsr.s	serc
	dbra	%d3,1b
	moveq	#32,%d0
	bsr.s	serc
	movem.l	(%sp)+,%d0-%d3
	rts
sersig:	movem.l	%d0-%d2,-(%sp)
	move.l	%a2,%d0
	bsr.s	serhex
	move.l	key,%d0
	bsr.s	serhex
	move.l	%d2,%d0
	bsr.s	serhex
	bsr.s	sernl
	movem.l	(%sp)+,%d0-%d2
	rts
sernl:	move.l	%d0,-(%sp)
	moveq	#10,%d0
	bsr.s	serc
	move.l	(%sp)+,%d0
	rts
serstr:	move.l	%d0,-(%sp)
1:	moveq	#0,%d0
	move.b	(%a0)+,%d0
	beq.s	2f
	bsr.s	serc
	bra.s	1b
2:	move.l	(%sp)+,%d0
	rts
serc:	and.w	#0xff,%d0
	or.w	#0x100,%d0
	move.w	%d0,0xdff030
	rts

tests:	.long	t_rom,n_rom, t_fast,n_fast, t_chip,n_chip, t_off,n_off, t_smcc,n_smcc, t_smcf,n_smcf, t_rand,n_rand, 0
s_title:.byte	0,0
	.asciz	"CHAMELEON96 MINIMIG BOARD TEST"
s_cpu0:	.byte	2,0
	.asciz	"CPU 68000"
s_cpu1:	.byte	2,0
	.asciz	"CPU 68020"
s_cpu2:	.byte	2,0
	.asciz	"CPU 68030"
s_fast:	.byte	2,16
	.asciz	"FAST RAM "
s_mb:	.asciz	" MB"
s_2mb:	.byte	4,0
	.asciz	"SET CHIP RAM TO 2 MB"
n_rom:	.byte	5,0
	.asciz	"1 ROM"
n_fast:	.byte	7,0
	.asciz	"2 FAST RAM"
n_chip:	.byte	9,0
	.asciz	"3 CHIP RAM"
n_off:	.byte	11,0
	.asciz	"4 STORE WITH CACHES OFF"
n_smcc:	.byte	13,0
	.asciz	"5 NEW CODE IN CHIP RAM"
n_smcf:	.byte	15,0
	.asciz	"6 NEW CODE IN FAST RAM"
n_rand:	.byte	17,0
	.asciz	"7 RANDOM PROGRAMS"
s_run:	.asciz	"         "
s_ok:	.asciz	"OK      "
s_none:	.asciz	"-       "
s_at:	.asciz	"AT "
s_want:	.asciz	" WANT "
s_got:	.asciz	" GOT "
s_pass:	.byte	20,0
	.asciz	"PASSES "
s_errs:	.byte	20,18
	.asciz	"ERRORS "
s_exc:	.byte	22,0
	.asciz	"EXCEPTION "
s_pc:	.asciz	" PC "
s_sr:	.asciz	" SR "
s_serp:	.asciz	"PASS "
s_sers:	.asciz	"SIG "
	.balign	2
