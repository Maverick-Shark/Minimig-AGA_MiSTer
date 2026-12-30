# Sourced by the full-system and standalone Fast RAM tests from rtl/
# The result stays in $O until the VHDL changes, or another checkout is tested there
if [ ! -f "$O/tg68.v" ] || [ "$(cat "$O/tg68.sum" 2>/dev/null)" != "$(cat tg68k/*.vhd | cksum)" ]; then       # TG68K: VHDL -> Verilog, with lower-case ports
  G="--std=08 -frelaxed -fsynopsys --workdir=$O/gh"
  ghdl -a $G tg68k/TG68K_Pack.vhd tg68k/TG68K_ALU.vhd tg68k/TG68K_MMU030.vhd tg68k/TG68KdotC_Kernel.vhd 2> "$O/gh.log"
  (cd "$O" && ghdl --synth $G --latches --out=verilog -gsr_read=2 -gvbr_stackframe=2 -gextaddr_mode=2 -gmul_mode=2 -gdiv_mode=2 -gbitfield=2 TG68KdotC_Kernel 2> synth.log) | sed -E 's/\bTG68KdotC_Kernel\b/tg68_core/g' > "$O/tg68.v"
  python3 -I - "$O/tg68.v" <<'P'
import re, sys
s = open(sys.argv[1]).read(); i = s.index('module tg68_core'); h = s[i:s.index(');', i)]
p = re.findall(r'(input|output)\s+(\[[^\]]+\])?\s*(\w+)', h)
s += "module TG68KdotC_Kernel #(parameter sr_read=2,vbr_stackframe=2,extaddr_mode=2,mul_mode=2,div_mode=2,bitfield=2)(\n" + \
     ",\n".join("%s %s %s" % (d, r, n.lower()) for d, r, n in p) + ");\ntg68_core c(" + \
     ",".join(".%s(%s)" % (n, "1'b0" if n == 'berr' else n.lower()) for d, r, n in p) + ");\nendmodule\n"
open(sys.argv[1], "w").write(s)
P
  cat tg68k/*.vhd | cksum > "$O/tg68.sum"
fi
