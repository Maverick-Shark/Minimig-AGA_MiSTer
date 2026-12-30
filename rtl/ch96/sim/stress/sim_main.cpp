// Drives clk_114 and clk_28 (4:1, coincident edges) and loads the program images.
//   +img=PREFIX  the program (PREFIX.chip, .rom and .fast from prog68k.py)
//   +cpu=N       cpucfg: 3 = 68020 Max, 7 = 68EC020, 6 = 68EC030, 2 = 68030
//   +mb=N        Fast RAM: 2, 4 or 8        +cyc=N   how many clk_28 clocks
//   +mc=1        the CPU signals are random in the first clk_114 cycle after they change
//   +cachecfg=N +c32=N +irq=N      the core's cache options, 32-bit Chip RAM accesses, interrupts
//   +lat=N +latr=N +busy=N +gap=N +hog=N      the DDR3 port: latency, its random part, waitrequest, gaps, long stalls
//   +map=1       branches that place Fast RAM at the Amiga address modulo 8 MB (all but ch96_new and ch96_cld)
#include "Vtb_cpu.h"
#include "Vtb_cpu___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

static std::vector<uint8_t> read_file(const std::string &name)
{
	std::vector<uint8_t> v;
	if (FILE *f = fopen(name.c_str(), "rb")) {
		int c;
		while ((c = fgetc(f)) != EOF) v.push_back(c);
		fclose(f);
	}
	return v;
}

int main(int argc, char **argv)
{
	auto *cx = new VerilatedContext;
	cx->commandArgs(argc, argv);
	auto *top = new Vtb_cpu(cx);
	auto *r = top->rootp;
	auto arg = [&](const char *name, long def) {
		std::string k = std::string("+") + name + "=";
		for (int i = 1; i < argc; i++) if (!strncmp(argv[i], k.c_str(), k.size())) return strtol(argv[i] + k.size(), 0, 0);
		return def;
	};
	std::string img;
	for (int i = 1; i < argc; i++) if (!strncmp(argv[i], "+img=", 5)) img = argv[i] + 5;
	int mb = arg("mb", 8);
	bool map = arg("map", 0);
	long cycles = arg("cyc", 400000);
	top->cpucfg = arg("cpu", 3);
	top->fastcfg = mb == 8 ? 3 : mb == 4 ? 2 : mb == 2 ? 1 : 0;
	top->cachecfg = arg("cachecfg", 3);
	top->c32en = arg("c32", 1);
	top->mc = arg("mc", 0);
	top->irqs = arg("irq", 1);
	top->lat_min = arg("lat", 20);
	top->lat_rnd = arg("latr", 12);
	top->busy_p = arg("busy", 40);
	top->gap_p = arg("gap", 10);
	top->hog_p = arg("hog", 4);

	auto put = [&](uint32_t a, const std::vector<uint8_t> &b) {
		for (size_t i = 0; i + 1 < b.size(); i += 2) {
			uint32_t x = (a + i) & 0xFFFFFF, p = ~0u;
			uint16_t w = (b[i] << 8) | b[i+1];
			r->tb_cpu__DOT__bus[x >> 1] = w;
			r->tb_cpu__DOT__ref_[x >> 1] = w;
			if (x >= 0x200000 && x < 0xA00000) p = map ? (x & 0x7FFFFF) : x - 0x200000;
			else if (x >= 0xF80000) p = 0x800000 + (x & 0x7FFFFF);
			if (p == ~0u) continue;
			uint64_t &m = r->tb_cpu__DOT__ddr__DOT__mem[p >> 3];
			int s = ((p >> 1) & 3) * 16;
			m = (m & ~(0xFFFFull << s)) | ((uint64_t)w << s);
		}
	};
	// a random background, so that a word from the wrong address is noticed
	uint32_t s = 12345;
	auto noise = [&](size_t n) {
		std::vector<uint8_t> b(n);
		for (auto &x : b) { s ^= s << 13; s ^= s >> 17; s ^= s << 5; x = s; }
		return b;
	};
	put(0, noise(0x200000)); put(0x200000, noise(0x800000)); put(0xF80000, noise(0x80000));
	auto rom = read_file(img + ".rom");
	if (rom.empty()) { fprintf(stderr, "no program %s\n", img.c_str()); return 2; }
	put(0, read_file(img + ".chip")); put(0xF80000, rom); put(0x200000, read_file(img + ".fast"));

	long half = 0, n28 = 0;
	auto step = [&]() {
		int ph = half & 7;
		top->clk114 = !(ph & 1);
		top->clk28 = ph < 4;
		if (ph == 0) n28++;
		top->eval();
		if (ph == 0) { top->first = 1; top->eval(); }
		if (ph == 2) { top->first = 0; top->eval(); }
		half++;
	};
	top->rst_n = 0; top->clk114 = 0; top->clk28 = 0; top->first = 0;
	for (int i = 0; i < 8 * 64; i++) step();
	top->rst_n = 1;

	// a CPU that fetches nothing for 65536 clocks has stopped
	uint32_t fetches = 0;
	bool stuck = false;
	while (n28 < cycles && top->n_err < 6 && !stuck) {
		step();
		if ((n28 & 0xFFFF) == 0 && (half & 7) == 0) { stuck = top->n_if == fetches; fetches = top->n_if; }
	}
	const char *res = top->n_err ? "FAIL" : stuck ? "HANG" : !top->n_done ? "SHORT" : "PASS";
	printf("%s cpu=%d mb=%d mc=%d %s  passes %u  fetches %u reads %u writes %u interrupts %u  chip bus %u  errors %u\n", res, top->cpucfg, mb,
	       top->mc, img.substr(img.rfind('/') + 1).c_str(), top->n_done, top->n_if, top->n_rd, top->n_wr, top->n_irq, top->n_chip, top->n_err);
	if (!strcmp(res, "SHORT")) printf("   no complete pass yet, more CYCLES needed\n");
	if (!strcmp(res, "HANG")) printf("   stuck at %08x\n", r->tb_cpu__DOT__cpu__DOT__cpu_addr_m);
	top->final();
	fflush(stdout);
	_Exit(strcmp(res, "PASS") ? 1 : 0);
}
