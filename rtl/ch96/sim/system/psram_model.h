// Two APS6404L chips and the clocks of the real PSRAM controller.
// The unit of time is 1/160 of a clk_28 period, one phase step of the PLL (0.22 ns).
#pragma once
#include <cstdint>
#include <deque>
#include <vector>

struct Aps {
	std::vector<uint8_t> mem = std::vector<uint8_t>(1 << 23);
	int D = 60;                      // from the clock edge through SCLK, tACLK and the pads to the capture register
	int W = 9;                       // how long before each change the data is unstable
	int Trel = 40;                   // the same way for the release after CE# rises
	bool qpi = false, rsten = false;
	int ph = 0, cnt = 0, half = 0, rn = 0;
	uint8_t cmd8 = 0, cmdq = 0, db = 0;
	uint32_t a = 0, ba = 0, rnd = 1234567;
	struct Ev { int64_t t; uint8_t v; };
	std::deque<Ev> ev;
	uint8_t cur = 0xF;
	bool ce_q = true;
	int high = 1000, minhigh = 1000, low = 0, maxlow = 0;
	uint64_t nrd = 0, nwr = 0;

	uint8_t junk() { rnd ^= rnd << 13; rnd ^= rnd >> 17; rnd ^= rnd << 5; return rnd >> 13; }
	void next() { ba = (ba & ~1023u) | ((ba + 1) & 1023); }

	// what the chip samples when SCLK rises
	void posedge(bool ce, uint8_t io, uint8_t) {
		if (ce) {
			if (low) { maxlow = std::max(maxlow, low); low = 0; high = 0; }
			high++; ph = cnt = half = 0;
			return;
		}
		if (!low && nrd + nwr > 0) minhigh = std::min(minhigh, high);
		low++; io &= 15;
		if (!qpi) {
			if (cnt < 8) { cmd8 = cmd8 << 1 | (io & 1); if (++cnt == 8) { if (cmd8 == 0x35) qpi = true; rsten = cmd8 == 0x66; } }
			return;
		}
		switch (ph) {
		case 0:
			cmdq = cmdq << 4 | io;
			if (++cnt == 2) {
				cnt = 0;
				if (cmdq == 0x99 && rsten) qpi = false;
				rsten = cmdq == 0x66;
				ph = (cmdq == 0xEB || cmdq == 0x02 || cmdq == 0x38) ? 1 : 9;
			}
			break;
		case 1:
			a = (a << 4 | io) & 0xFFFFFF;
			if (++cnt == 6) { cnt = 0; ba = a & 0x7FFFFF; half = 0; if (cmdq == 0xEB) { ph = 3; nrd++; } else { ph = 2; nwr++; } }
			break;
		case 2:
			db = db << 4 | io;
			if (++half == 2) { half = 0; mem[ba] = db; next(); }
			break;
		case 3: if (++cnt == 6) { ph = 4; rn = 0; } break;       // six wait clocks, data after the falling edge that follows
		}
	}
	void negedge(int64_t t) {
		if (ph != 4 || !qpi) return;
		ev.push_back({t + D, (uint8_t)(rn & 1 ? mem[ba] & 15 : mem[ba] >> 4)});
		if (rn++ & 1) next();
	}
	void ce_pin(int64_t t, bool ce) {
		if (ce && !ce_q) { while (!ev.empty() && ev.back().t > t + Trel) ev.pop_back(); ev.push_back({t + Trel, 0x10}); }
		ce_q = ce;
	}
	// what a register that samples at T takes
	uint8_t pad(int64_t t) {
		while (!ev.empty() && ev.front().t <= t) { cur = ev.front().v; ev.pop_front(); }
		if (cur & 0x10) return junk() & 15;                       // released: anything
		if (ev.empty() || ev.front().t - W >= t) return cur;
		uint8_t n = ev.front().v & 0x10 ? junk() & 15 : ev.front().v, m = junk() & 15;
		return (cur & m) | (n & ~m & 15);
	}
};
static Aps chip[2];
static int64_t n28 = 0, n114 = 0, nram = 0, ncap = 5;        // the next edge of each clock
static int phase_units = 5, step_wait = 0;
static bool rt_seen = false;
