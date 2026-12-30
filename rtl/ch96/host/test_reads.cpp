// Compile with the patched Main sources so process_read() and read_continue()
// use the actual file, IDE and MFM code. Only the board interfaces are stubbed.
#include <cassert>
#include <vector>
#include "ide.cpp"

void ReadTrack(adfTYPE*);
char is_minimig() { return 1; }
void a2065_poll() {}
void EnableIO() {}
void DisableIO() {}
uint16_t fpga_spi_fast(uint16_t) { return 0; }

static std::vector<uint8_t> ide_data;
void fpga_spi_fast_block_write(const uint16_t *buf, uint32_t words)
{
    if (words == 6) return; // task file registers
    auto bytes = reinterpret_cast<const uint8_t *>(buf);
    ide_data.insert(ide_data.end(), bytes, bytes + 2 * words);
}

// The first three words per floppy transaction report request, sync and length.
static bool floppy;
static unsigned phase;
static std::vector<uint16_t> mfm;
void EnableFpga() { floppy = true; phase = 0; }
void DisableFpga() { floppy = false; }
uint16_t fpga_spi(uint16_t value)
{
    if (!floppy) return 5; // request next IDE block
    ++phase;
    if (phase == 1) return mfm.size() < 2*544 ? CMD_RDTRK << 8 : 0;
    if (phase == 2) return 0x4489;
    if (phase > 3) mfm.push_back(value);
    return 0;
}

int main()
{
    uint8_t data[1024];
    for (unsigned j = 0; j < sizeof(data); ++j) data[j] = j ^ (j >> 5);
    int tests = 0;
    for (int length : {1024, 612, 512, 511, 1, 0}) {
        adfTYPE df0{};
        df0.tracks = 1;
        df0.track_prev = 1;
        FILE *image = df0.file.filp = tmpfile();
        assert(image && fwrite(data, 1, length, image) == size_t(length));
        for (int fast : {0, 1}) for (int multi : {0, 1}) {
            ide_config ide{};
            ide.drive[0].f = &df0.file;
            ide.drive[0].spb = 2;
            ide.regs.lba = 1;
            ide.regs.sector_count = 2;
            ide.regs.io_fast = fast;
            ide_data.clear();
            memset(ide_xfer_buf(&ide), 0xcd, ide_io_max_size*512);
            process_read(&ide, multi);
            if (ide.state == IDE_STATE_WAIT_RD) read_continue(&ide);
            // READ MULTIPLE fails the whole block. READ SECTORS may have
            // already delivered one complete sector before prefetch fails.
            size_t expected = length == 1024 ? 1024 : (!multi && length >= 512 ? 512 : 0);
            assert(ide_data.size() == expected);
            assert(!expected || !memcmp(data, ide_data.data(), expected));
            assert(ide.state == IDE_STATE_IDLE);
            assert(ide.regs.sector_count == 2 - expected/512);
            if (length != 1024) {
                assert(ide.regs.error == ATA_ERR_UNC);
                assert(ide.regs.status == (ATA_STATUS_RDY | ATA_STATUS_ERR | ATA_STATUS_IRQ));
            } else assert(!ide.regs.error);
            ++tests;
        }

        mfm.clear();
        ReadTrack(&df0);
        assert(mfm.size() == size_t(length/512)*544);
        if (length < 1024) {
            assert(df0.sector_offset == length/512);
            assert(!fseek(image, length, SEEK_SET));
            assert(fwrite(data+length, 1, 1024-length, image) == size_t(1024-length));
            ReadTrack(&df0);
        }
        assert(mfm.size() == 2*544);
        for (int j = 0; j < 512; ++j) {
            int k = (j/256)*544 + 32 + j%256;
            uint16_t word = ((mfm[k] & 0x5555) << 1) | (mfm[k+256] & 0x5555);
            assert(word == (data[2*j] << 8 | data[2*j+1]));
        }
        ++tests;
    }
    printf("PASS %d Main read cases\n", tests);
}
