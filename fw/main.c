// =============================================================================
// main.c - firmware demo SoC PicoRV32 + GPIO + TM1638 LED&KEY
//
// Perilaku:
//   * 7-segment menampilkan counter 32-bit (heksadesimal, 8 digit).
//   * Counter bertambah tiap TICK_MS milidetik.
//   * 8 LED menampilkan "running light"; selama ada tombol ditekan,
//     LED menunjukkan tombol mana yang ditekan (S1 -> LED1, dst).
//   * Tombol:
//       S1 : reset counter ke 0
//       S2 : pause / lanjut (titik digit paling kanan menyala saat pause)
//       S3 : ubah arah hitung (naik / turun)
//       S4 : ganti kecerahan display (0..7)
//       S5..S8 : hanya menyalakan LED masing-masing
//   * GPIO: gpio[7:0] (PMOD) = 8 bit bawah counter,
//           gpio[10:8] (LED RGB) = bit [4:2] counter (warna berganti).
// =============================================================================
#include "soc.h"

#ifndef TICK_MS
#define TICK_MS 100
#endif

// sumber clock 12 MHz -> 12000 siklus per ms
#define TICK_CYCLES ((uint32_t)TICK_MS * (CPU_HZ / 1000u))

// pola segmen {dp,g,f,e,d,c,b,a} untuk 0..F
static const uint8_t seg_hex[16] = {
    0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07,
    0x7F, 0x6F, 0x77, 0x7C, 0x39, 0x5E, 0x79, 0x71
};

static void show_hex(uint32_t value, uint32_t dp_mask)
{
    for (int i = 7; i >= 0; i--) {          // digit 7 = paling kanan = nibble 0
        uint32_t seg = seg_hex[value & 0xF];
        if (dp_mask & (1u << i))
            seg |= 0x80;
        TM_DIGIT(i) = seg;
        value >>= 4;
    }
}

int main(void)
{
    uint32_t counter    = 0;
    uint32_t running    = 1;
    int32_t  step       = 1;
    uint32_t brightness = 7;
    uint32_t prev_keys  = 0;
    uint32_t led_pos    = 0;
    int32_t  led_dir    = 1;

    GPIO_DIR = 0x07FF;                      // gpio[10:0] output
    GPIO_OUT = 0;
    TM_CTRL  = 0x8 | brightness;            // display ON
    TM_LEDS  = 0;

    uint32_t next_tick = rdcycle() + TICK_CYCLES;

    while (1) {
        // ---------------- baca tombol ----------------
        uint32_t keys    = TM_KEYS & 0xFF;
        uint32_t pressed = keys & ~prev_keys;   // deteksi tepi tekan
        prev_keys = keys;

        if (pressed & 0x01) counter = 0;
        if (pressed & 0x02) running = !running;
        if (pressed & 0x04) step = -step;
        if (pressed & 0x08) {
            brightness = (brightness + 1) & 7;
            TM_CTRL = 0x8 | brightness;
        }

        // ---------------- tick periodik ----------------
        if ((int32_t)(rdcycle() - next_tick) >= 0) {
            next_tick += TICK_CYCLES;
            if (running)
                counter += (uint32_t)step;

            // running light bolak-balik
            if (led_pos == 7) led_dir = -1;
            if (led_pos == 0) led_dir = 1;
            led_pos += (uint32_t)led_dir;
        }

        // ---------------- update output ----------------
        show_hex(counter, running ? 0 : 0x80);
        TM_LEDS  = keys ? keys : (1u << led_pos);
        GPIO_OUT = (counter & 0xFF) | (((counter >> 2) & 0x7) << 8);
    }
    return 0;
}
