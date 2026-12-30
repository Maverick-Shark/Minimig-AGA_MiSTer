// Drives the whole core (tb_top.sv): the clocks, Main's side of the HPS bus and the images in memory.
//   --img PREFIX   a program of prog68k.py (random --system, smc-*, disk-*). Every word the CPU reads is compared
//   --rom FILE     a Kickstart-like ROM of 512 KB at $F80000 (the free AROS ROM works), --ext FILE its half at $E00000
//   --cpu N        Main's CPU byte: 0x23 68EC020, 0x03 68020 Max, 0x62 0xA2 0x22 68EC030 and 0x42 0x82 0x02 68030 (40, 50 MHz, Max), 0 68000
//   --mem N        Main's memory byte: 0x13, 0x23 or 0x33 for 2 MB Chip RAM with 2, 4 or 8 MB Fast RAM
//   --ms N         how long to run (simulated)            --progress  a line every 100 ms
//   --frame FILE   keep the last complete picture (PPM)
//   --hdf FILE     a hard disk image with an RDB. Writes stay in memory
//   --ide-fast     Main sets DRQ before it sends the data, as it does for fast reads
//   --ide-pace N   clocks between two words from Main     --ide-gap N  a random pause of up to N clocks ...
//   --ide-gapn N   ... about once in N words
//   +lat=N +latr=N the DDR3 port's latency and its random part, in clk_114 clocks
// With the real PSRAM controller (REALPS=1 bash build.sh), in units of 0.22 ns:
//   --psd N        round trip from the clock edge to the data at the register   --psk N  how much later the second chip is
//   --psw N        how long the data is unstable at each change
#include "Vtb_top.h"
#include "Vtb_top___024root.h"
#include "verilated.h"
#include "svdpi.h"
#include <algorithm>
#include <array>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <vector>

#define EMU(x) top->rootp->tb_top__DOT__emu__DOT__##x
#define TB(x)  top->rootp->tb_top__DOT__##x

extern "C" void ddr_poke64(unsigned int waddr, unsigned long long data);
extern "C" unsigned long long ddr_peek64(unsigned int waddr);

static Vtb_top *top;
static uint64_t halfstep = 0;                    // clk_114 half periods
static const double CLK114_HZ = 113.5e6;
static double sim_ms() { return halfstep / (2.0 * CLK114_HZ) * 1000.0; }

static bool prog = false;
static uint32_t prog_loops = 0, prog_errs = 0;
static const char *frame_path = nullptr;
#ifdef REALPS
#include "psram_model.h"
static int psD = 60, psK = 3, psW = 12;
#endif

static void capture_video()
{
	static bool old_clk = false, old_vs = false, old_de = false;
	static std::vector<std::vector<uint8_t>> lines;
	bool clk = top->video_clk;
	if (clk && !old_clk && top->video_ce) {
		if (top->video_vs && !old_vs) {
			size_t width = 0;
			for (const auto &line : lines) width = std::max(width, line.size() / 3);
			FILE *f = (width >= 100 && lines.size() >= 100) ? fopen(frame_path, "wb") : nullptr;
			if (f) {
				fprintf(f, "P6\n%zu %zu\n255\n", width, lines.size());
				for (auto &line : lines) { line.resize(width * 3); fwrite(line.data(), 1, line.size(), f); }
				fclose(f);
			}
			lines.clear();
		}
		old_vs = top->video_vs;
		if (top->video_de) {
			if (!old_de) lines.emplace_back();
			if (!lines.empty()) lines.back().insert(lines.back().end(), {(uint8_t)top->video_r, (uint8_t)top->video_g, (uint8_t)top->video_b});
		}
		old_de = top->video_de;
	}
	old_clk = clk;
}

// the CPU's writes on the chip bus
static void monitor()
{
	if (!top->mon_wr) return;
	uint32_t a = top->mon_addr << 1;
	if (prog && a == 0xDFF180) prog_loops++;
	if (prog && a == 0xDFF182) { printf("SELF-CHECK failed in the program, code %04x at %.4f ms\n", top->mon_data, sim_ms()); prog_errs++; }
	if (!prog && a == 0xDFF030) { int c = top->mon_data & 0xFF; if (c == '\n' || (c >= 32 && c < 127)) putchar(c); fflush(stdout); }   // serial port
}

// one clk_114 half period; clk_28 rises with every fourth clk_114 edge
static void step_half()
{
	int phase = halfstep % 8;
	top->clk_50 = (halfstep / 2) & 1;
#ifdef REALPS
	// clk_114 toggles every 20 units, clk_28 every 80, clk_ram every 16, clk_cap as clk_ram but later
	int64_t tend = (int64_t)(halfstep + 1) * 20;
	while (true) {
		int64_t t = std::min(std::min(n28, n114), std::min(nram, ncap));
		if (t >= tend) break;
		bool ramup = false;
		if (t == n28)  { EMU(clocks_ch96__DOT__csys) = (n28 / 80 % 2) == 0; n28 += 80; }
		if (t == n114) { EMU(clocks_ch96__DOT__c114) = (n114 / 20 % 2) == 0; n114 += 20; }
		if (t == ncap) {
			EMU(clocks_ch96__DOT__ccap) = !EMU(clocks_ch96__DOT__ccap); ncap += 16;
			TB(ps_i0) = chip[0].pad(t); TB(ps_i1) = chip[1].pad(t);
		}
		if (t == nram) {
			ramup = (nram / 16 % 2) == 0; EMU(clocks_ch96__DOT__cram) = ramup; nram += 16;
			if (ramup) { chip[0].posedge(TB(ps_ce) & 1, TB(ps_o0), TB(ps_e0)); chip[1].posedge(TB(ps_ce) >> 1 & 1, TB(ps_o1), TB(ps_e1)); }
			else { chip[0].negedge(t); chip[1].negedge(t); }
		}
		top->eval();
		if (!ramup) continue;
		chip[0].ce_pin(t, TB(ps_ce) & 1); chip[1].ce_pin(t, TB(ps_ce) >> 1 & 1);
		bool q = EMU(clocks_ch96__DOT__rtgl);    // phase steps, as psram_dps_mgmt does them (shorter)
		if (q != rt_seen) { rt_seen = q; step_wait = 40; }
		else if (step_wait && !--step_wait) {
			int d = EMU(clocks_ch96__DOT__rup) ? 1 : -1;
			ncap += d; phase_units += d; EMU(clocks_ch96__DOT__dtgl) = !EMU(clocks_ch96__DOT__dtgl);
		}
	}
#else
	EMU(clocks_ch96__DOT__c114) = !(phase & 1);
	EMU(clocks_ch96__DOT__csys) = phase < 4;
	top->eval();
#endif
	if (frame_path) capture_video();
	halfstep++;
	if (phase == 0) monitor();
}
static void sys_cycles(int n) { for (int i = 0; i < n * 8; i++) step_half(); }

// Main's spi_uio_cmd: io_enable, then one strobe per 16-bit word. GAP: clocks after the strobe. The IDE buffers
// need five clocks for each word that is read, the HPS bus takes longer than that.
static std::vector<uint16_t> uio(const std::vector<uint16_t> &w, int gap)
{
	std::vector<uint16_t> r;
	top->hps_uio = 1; sys_cycles(2);
	for (uint16_t x : w) {
		top->hps_din = x;
		top->hps_strobe = 1; sys_cycles(1);
		top->hps_strobe = 0; sys_cycles(gap);
		r.push_back(top->hps_dout);
	}
	top->hps_uio = 0; sys_cycles(4);
	return r;
}
static void uio_cmd(const std::vector<uint16_t> &w) { uio(w, 3); }
static std::vector<uint16_t> uio_read(const std::vector<uint16_t> &w) { return uio(w, 6); }

// ---------------------------------------------------------------- the hard disk, as Main's ide.cpp serves it
static bool ide_fast = false;
static int ide_pace = 4, ide_gap = 0, ide_gapn = 40;
static uint32_t ide_rand() { static uint32_t r = 777; r ^= r << 13; r ^= r >> 17; r ^= r << 5; return r; }

struct Ide {
	FILE *disk = nullptr;
	uint32_t sectors = 0, heads = 0, spt = 0, lba = 0;
	unsigned count = 0, block = 16, transfer = 0;
	bool reset = false, multi = false, writing = false, write_irq = false;
	uint16_t regs[6] = {}, regs0 = 0;
	std::map<uint32_t, std::array<uint8_t, 512>> changed;

	bool open(const char *path) {
		disk = fopen(path, "rb");
		if (!disk) { perror(path); return false; }
		uint8_t b[512];
		if (fread(b, 1, sizeof b, disk) != sizeof b || memcmp(b, "RDSK", 4)) { fprintf(stderr, "[ide] expected an image with an RDB\n"); return false; }
		auto be32 = [&](int p) { return uint32_t(b[p]) << 24 | uint32_t(b[p+1]) << 16 | uint32_t(b[p+2]) << 8 | b[p+3]; };
		spt = be32(68); heads = be32(72);
		if (!heads || heads > 16 || !spt || spt > 255 || fseek(disk, 0, SEEK_END)) { fprintf(stderr, "[ide] unsupported geometry\n"); return false; }
		sectors = ftell(disk) / 512;
		return true;
	}
	void write_regs() { uio_cmd({0x61, 0xf000, 0, regs[0], regs[1], regs[2], regs[3], regs[4], regs[5]}); }
	void get_regs() {
		auto v = uio_read({0x62, 0xf000, 0, 0, 0, 0, 0, 0, 0});
		for (int i = 0; i < 6; i++) regs[i] = v[i+3];
		regs0 = regs[0];
	}
	void status(uint8_t value, uint8_t size = 0, uint8_t error = 0) {
		regs[0] = size | (error << 8);
		regs[5] = (regs[5] & 0xff) | ((value | ((value & 0x81) ? 0 : 0x10)) << 8);
		write_regs();
	}
	void data_write(const std::vector<uint16_t> &data) {
		std::vector<uint16_t> w = {0x61, 0xf0ff, 0};
		w.insert(w.end(), data.begin(), data.end());
		if (!ide_fast) { uio_cmd(w); return; }
		top->hps_uio = 1; sys_cycles(2);
		for (uint16_t x : w) {
			top->hps_din = x; top->hps_strobe = 1; sys_cycles(1); top->hps_strobe = 0;
			sys_cycles(ide_pace - 1 + ((ide_gap && ide_rand() % ide_gapn == 0) ? ide_rand() % ide_gap : 0));
		}
		top->hps_uio = 0; sys_cycles(4);
	}
	std::vector<uint16_t> data_read(unsigned words) {
		std::vector<uint16_t> w(words + 3, 0);
		w[0] = 0x62; w[1] = 0xf0ff;
		auto r = uio_read(w);
		return std::vector<uint16_t>(r.begin() + 3, r.end());
	}
	void set_position(uint32_t pos) {
		--pos;
		uint8_t dev = regs[5] & 0xff;
		if (dev & 0x40) {
			regs[1] = (regs[1] & 0xff) | ((pos & 0xff) << 8);
			regs[2] = pos >> 8;
			dev = (dev & 0xf0) | ((pos >> 24) & 15);
		} else {
			regs[1] = (regs[1] & 0xff) | (((pos % spt) + 1) << 8);
			regs[2] = pos / (heads * spt);
			dev = (dev & 0xf0) | (pos / spt) % heads;
		}
		regs[5] = (regs[5] & 0xff00) | dev;
	}
	bool read_sector(uint32_t n, uint8_t *buf) {
		auto it = changed.find(n);
		if (it != changed.end()) { memcpy(buf, it->second.data(), 512); return true; }
		return n < sectors && !fseek(disk, uint64_t(n) * 512, SEEK_SET) && fread(buf, 1, 512, disk) == 512;
	}
	void next_block() {
		transfer = std::min(count, multi ? block : 1u);
		if (!transfer || lba + transfer > sectors) { status(0x45, 0, 4); count = 0; return; }
		if (writing) { status(0x48 | (write_irq ? 4 : 0), transfer); write_irq = true; return; }
		std::vector<uint16_t> data(transfer * 256);
		for (unsigned s = 0; s < transfer; s++) {
			uint8_t b[512];
			if (!read_sector(lba + s, b)) { status(0x45, 0, 4); count = 0; return; }
			for (unsigned i = 0; i < 256; i++) data[s*256+i] = b[2*i] | (b[2*i+1] << 8);
		}
		lba += transfer; count -= transfer;
		regs[1] = (regs[1] & 0xff00) | (count & 0xff);
		set_position(lba);
		if (ide_fast && (regs0 & 2)) {
			status(0x6c | (count ? 0 : 2), transfer);
			if (ide_gap) sys_cycles(ide_rand() % ide_gap + 1);
			data_write(data);
			return;
		}
		data_write(data);
		status(0x4c | (count ? 0 : 2), transfer);
	}
	void finish_write() {
		auto data = data_read(transfer * 256);
		for (unsigned s = 0; s < transfer; s++)
			for (unsigned i = 0; i < 256; i++) { changed[lba+s][2*i] = data[s*256+i]; changed[lba+s][2*i+1] = data[s*256+i] >> 8; }
		lba += transfer; count -= transfer;
		regs[1] = (regs[1] & 0xff00) | (count & 0xff);
		set_position(lba);
		if (count) next_block(); else status(0x44);
	}
	void identify() {
		std::vector<uint16_t> id(256, 0);
		id[0] = 0x40; id[1] = sectors / (heads*spt); id[3] = heads; id[4] = 512*spt; id[5] = 512; id[6] = spt;
		for (int i = 27; i <= 46; i++) id[i] = 0x2020;
		id[47] = 0x8020; id[48] = 1; id[49] = 0x200; id[50] = 0x4001; id[53] = 7; id[54] = id[1]; id[55] = heads; id[56] = spt;
		id[57] = id[60] = sectors; id[58] = id[61] = sectors >> 16; id[59] = 0x110; id[80] = 0x7e;
		id[82] = id[85] = 0x4200; id[83] = id[86] = 0x7000; id[84] = id[87] = 0x4000;
		data_write(id);
		memset(regs, 0, sizeof regs);
		status(0x4e, 1);
	}
	void poll(unsigned req) {
		if (req == 0) { if (reset) { reset = false; status(0x40); } return; }
		if (req == 6) {
			if (reset) return;
			get_regs();
			regs[1] = 0x0101; regs[2] = (regs[5] & 0x10) ? 0xffff : 0; regs[3] = regs[4] = 0; regs[5] &= 0xfff0;
			status(0x80);
			reset = true;
			return;
		}
		if (req == 5) { if (writing) finish_write(); else next_block(); return; }
		if (req != 4) { fprintf(stderr, "[ide] unexpected request %u\n", req); return; }
		get_regs();
		uint8_t cmd = regs[5] >> 8, dev = regs[5] & 0xff;
		if (dev & 0x10) { status(0x45, 0, 4); return; }
		if (cmd == 0xec) { identify(); return; }
		if (cmd == 0xc6) { block = regs[1] & 255; if (!block || block > 32) status(0x45, 0, 4); else status(0x44); return; }
		if (cmd == 0x91) { spt = regs[1] & 255; heads = (dev & 15) + 1; if (!spt) status(0x45, 0, 4); else status(0x44); return; }
		if ((cmd >= 0x10 && cmd <= 0x1f) || cmd == 0x40 || cmd == 0x70 || cmd == 0x90 || cmd == 0xe3) {
			if (cmd <= 0x1f) regs[2] = 0;
			status(0x44, 0, cmd == 0x90 ? 1 : 0);
			return;
		}
		writing = cmd == 0x30 || cmd == 0x31 || cmd == 0xc5;
		multi = cmd == 0xc4 || cmd == 0xc5;
		if (!writing && !multi && cmd != 0x20 && cmd != 0x21) { fprintf(stderr, "[ide] unsupported command %02x\n", cmd); status(0x45, 0, 4); return; }
		lba = (dev & 0x40) ? ((dev & 15) << 24) | (uint32_t(regs[2]) << 8) | (regs[1] >> 8)
		                   : (uint32_t(regs[2]) * heads + (dev & 15)) * spt + (regs[1] >> 8) - 1;
		count = regs[1] & 255; if (!count) count = 256;
		write_irq = false;
		next_block();
	}
};

// ---------------------------------------------------------------- memory images
static std::vector<uint8_t> read_file(const std::string &name)
{
	std::vector<uint8_t> v;
	if (FILE *f = fopen(name.c_str(), "rb")) { int c; while ((c = fgetc(f)) != EOF) v.push_back(c); fclose(f); }
	return v;
}
// an Amiga address: Chip RAM in the PSRAM model, Fast RAM and Kickstart in DDR3, all of it in the reference
static void put(uint32_t a, const std::vector<uint8_t> &b)
{
	for (size_t i = 0; i + 1 < b.size(); i += 2) {
		uint32_t x = (a + i) & 0xFFFFFF;
		uint16_t w = (b[i] << 8) | b[i+1];
		TB(ref_)[x >> 1] = w;
		if (x < 0x200000) {
#ifdef REALPS
			chip[0].mem[x >> 1] = w >> 8; chip[1].mem[x >> 1] = w; TB(refm)[x >> 1] = w;
#else
			EMU(chipram__DOT__mem)[x >> 1] = w;
#endif
			continue;
		}
		uint32_t q = x < 0xA00000 ? 0x18000000 + x - 0x200000 : 0x18800000 + (x & 0x7FFFFF);
		int s = ((q >> 1) & 3) * 16;
		ddr_poke64(q >> 3, (ddr_peek64(q >> 3) & ~(0xFFFFull << s)) | ((uint64_t)w << s));
	}
}
static std::vector<uint8_t> noise(size_t n)
{
	static uint32_t s = 12345;
	std::vector<uint8_t> b(n);
	for (auto &x : b) { s ^= s << 13; s ^= s >> 17; s ^= s << 5; x = s; }
	return b;
}

int main(int argc, char **argv)
{
	Verilated::commandArgs(argc, argv);
	Verilated::assertOn(false);              // fx68k's unique cases see its registers before reset
	top = new Vtb_top;
	std::string rom, ext, img;
	const char *hdf = nullptr;
	double run_ms = 30;
	int cpu = 3, mem = 0x33;
	bool progress = false;
	for (int i = 1; i < argc; i++) {
		std::string a = argv[i];
		auto next = [&]() { return i + 1 < argc ? argv[++i] : (char *)""; };
		if (a == "--rom") rom = next();
		else if (a == "--ext") ext = next();
		else if (a == "--img") img = next();
		else if (a == "--cpu") cpu = strtol(next(), nullptr, 0);
		else if (a == "--mem") mem = strtol(next(), nullptr, 0);
		else if (a == "--ms") run_ms = atof(next());
		else if (a == "--hdf") hdf = next();
		else if (a == "--ide-fast") ide_fast = true;
		else if (a == "--ide-pace") ide_pace = atoi(next());
		else if (a == "--ide-gap") ide_gap = atoi(next());
		else if (a == "--ide-gapn") ide_gapn = atoi(next());
		else if (a == "--frame") frame_path = next();
		else if (a == "--progress") progress = true;
#ifdef REALPS
		else if (a == "--psd") psD = atoi(next());
		else if (a == "--psk") psK = atoi(next());
		else if (a == "--psw") psW = atoi(next());
#endif
		else if (a[0] != '+') { fprintf(stderr, "unknown option %s, see sim_main.cpp\n", a.c_str()); return 2; }
	}
	Ide ide;
	if (hdf && !ide.open(hdf)) return 2;
#ifdef REALPS
	chip[0].D = psD; chip[1].D = psD + psK;
	for (auto &c : chip) { c.W = psW; c.Trel = c.D - 11; }
#endif

	top->reset = 1; top->hps_uio = 0; top->hps_fpga = 0; top->hps_strobe = 0; top->hps_din = 0;
	sys_cycles(64);
	svSetScope(svGetScopeFromName("TOP.tb_top.ddr3"));
	put(0, noise(0x200000)); put(0x200000, noise(0x800000)); put(0xF80000, noise(0x80000));   // a word from a wrong address is noticed
	prog = !img.empty();
	auto k = read_file(prog ? img + ".rom" : rom);
	if (k.empty()) { fprintf(stderr, "no program: give --img or --rom\n"); return 2; }
	if (!prog && k.size() == 0x40000) k.insert(k.end(), k.begin(), k.begin() + 0x40000);
	put(0xF80000, k);
	if (prog) { put(0, read_file(img + ".chip")); put(0x200000, read_file(img + ".fast")); }
	if (!ext.empty()) put(0xE00000, read_file(ext));
	top->reset = 0;
#ifdef REALPS
	EMU(clocks_ch96__DOT__lck) = 1;
	for (int n = 0; !EMU(chipram_ready) && n < 400000; n += 16) sys_cycles(16);
	printf("[psram] calibrated in %.2f ms: C=%d S=%d eye %d steps, phase %d\n", sim_ms(), (int)EMU(chipram__DOT__cal__DOT__c_star),
	       (int)EMU(chipram__DOT__cal__DOT__s_star), (int)EMU(chipram__DOT__cal__DOT__eye_len), phase_units);
	for (auto &c : chip) c.minhigh = 1000;
	if (!EMU(chipram_ready)) { printf("FAIL no calibration\n"); return 1; }
#endif
	sys_cycles(256);

	// Main's ApplyConfiguration: halt, the configuration, the status, reset, run
	uio_cmd({0xF1, 0x04});
	uio_cmd({0xF3, 0x10});                                  // chipset: AGA
	uio_cmd({0xF4, (uint16_t)cpu});
	uio_cmd({0xF5, (uint16_t)mem});
	uio_cmd({0xF7, 0x00});                                  // no floppy
	if (hdf) {
		uio_cmd({0x61, 0xf006, 0, 0x0009});
		uio_cmd({0x61, 0xf006, 0, 0x0080});
		uio_cmd({0x61, 0xf006, 0, 0x0200});
	}
	uio_cmd({0xF8, (uint16_t)(hdf ? 0x03 : 0)});
	uio_cmd({0x1E, 0, 0, 0, 0, 0, 0, 0, 0});
	uio_cmd({0xF1, 0x07});
	sys_cycles(1000);
	uio_cmd({0xF1, 0x00});
	sys_cycles(4000);
	EMU(minimig__DOT__CONTROL1__DOT__rst_cnt) = 4;          // not the whole 80 ms of reset

	uint64_t end = halfstep + (uint64_t)(run_ms / 1000.0 * 2.0 * CLK114_HZ), report = halfstep;
	uint32_t fetches = 0;
	bool stuck = false;
	while (halfstep < end && prog_errs < 4 && top->chk_err < 12 && !stuck) {
		step_half();
		if (hdf && halfstep % 1024 == 0) ide.poll(top->dbg_ide_req);
		if (prog && halfstep % (1 << 20) == 0) { stuck = top->chk_if == fetches; fetches = top->chk_if; }
		if (progress && halfstep >= report) {
			printf("[sim] %.1f ms  CPU at %08X\n", sim_ms(), EMU(cpu_wrapper__DOT__cpu_addr_m));
			fflush(stdout);
			report += (uint64_t)(0.1 * 2.0 * CLK114_HZ);
		}
	}
	bool bad = top->chk_err || prog_errs;
	const char *res = bad ? "FAIL" : stuck ? "HANG" : prog && !prog_loops ? "SHORT" : "PASS";
	std::string name = prog ? img : rom;
	printf("%s cpu %02x mem %02x %s %.1f ms  passes %u  fetches %u reads %u writes %u (chip reads %u)  blits %d copper %d  cache clears %d  errors %u+%u\n",
	       res, cpu, mem, name.substr(name.rfind('/') + 1).c_str(), sim_ms(), prog_loops, top->chk_if, top->chk_rd, top->chk_wr, top->chk_chip,
	       (int)TB(n_blt), (int)TB(n_cop), (int)TB(n_clr), top->chk_err, prog_errs);
	if (!strcmp(res, "SHORT")) printf("   no complete pass yet, a longer --ms is needed\n");
	if (stuck) printf("   stuck at %08x\n", EMU(cpu_wrapper__DOT__cpu_addr_m));
	if (TB(n_inclr)) { printf("FAIL %d lookups while the cache was being cleared\n", (int)TB(n_inclr)); bad = true; }
#ifdef REALPS
	int diff = 0;
	for (int i = 0; i < (1 << 20); i++) diff += (uint16_t)(chip[0].mem[i] << 8 | chip[1].mem[i]) != TB(refm)[i];
	printf("[psram] DMA reads %d (wide %d) wrong %d, CPU reads %d writes %d wrong %d, words that differ at the end %d, overrun %d\n",
	       (int)TB(n_dr), (int)TB(n_dr48), (int)TB(n_dbad), (int)TB(n_cr), (int)TB(n_cw), (int)TB(n_cbad), diff, (int)EMU(chipram__DOT__bridge__DOT__overrun));
	printf("[psram] CE# high at least %d clocks, low at most %d. Clocks from the data to its use: CPU %d, second word %d, DMA %d, wide %d\n",
	       std::min(chip[0].minhigh, chip[1].minhigh), std::max(chip[0].maxlow, chip[1].maxlow), (int)TB(h_cpu), (int)TB(h_cpu2), (int)TB(h_dma), (int)TB(h_48));
	bad |= TB(n_dbad) || TB(n_cbad) || diff || EMU(chipram__DOT__bridge__DOT__overrun);
#else
	if (EMU(chipram__DOT__n_bad)) { printf("FAIL %d DMA slots announced wrongly\n", (int)EMU(chipram__DOT__n_bad)); bad = true; }
#endif
	top->final();
	fflush(stdout);
	_Exit(bad ? 1 : strcmp(res, "PASS") ? 3 : 0);
}
