// soc.h - peta memori SoC PicoRV32 (lihat rtl/soc_picorv32/top_soc_picorv32.v)
#ifndef SOC_H
#define SOC_H
#include <stdint.h>

#define REG32(addr)     (*(volatile uint32_t *)(addr))

// ---- GPIO (0x0002_0000) ----
#define GPIO_BASE       0x00020000u
#define GPIO_OUT        REG32(GPIO_BASE + 0x00)   // RW nilai output
#define GPIO_DIR        REG32(GPIO_BASE + 0x04)   // RW 1 = output
#define GPIO_IN         REG32(GPIO_BASE + 0x08)   // RO nilai pin

// ---- TM1638 LED&KEY (0x0003_0000) ----
#define TM_BASE         0x00030000u
#define TM_CTRL         REG32(TM_BASE + 0x00)     // [3] ON, [2:0] kecerahan
#define TM_LEDS         REG32(TM_BASE + 0x04)     // LED1..LED8
#define TM_KEYS         REG32(TM_BASE + 0x08)     // S1..S8 (RO)
#define TM_STATUS       REG32(TM_BASE + 0x0C)     // [31:16] frame counter
#define TM_DIGIT(i)     REG32(TM_BASE + 0x10 + 4 * (i))  // segmen digit i (0 = kiri)

#define CPU_HZ          12000000u

static inline uint32_t rdcycle(void)
{
    uint32_t c;
    __asm__ volatile ("rdcycle %0" : "=r"(c));
    return c;
}

#endif
