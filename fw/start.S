// start.S - kode startup PicoRV32
//   1. set stack pointer ke puncak RAM
//   2. salin .data dari ROM ke RAM, nolkan .bss
//   3. panggil main()
    .section .text.start
    .global _start
_start:
    la   sp, _stack_top

    // salin .data (LMA di ROM -> VMA di RAM)
    la   a0, _data_lma
    la   a1, _data_start
    la   a2, _data_end
1:  bgeu a1, a2, 2f
    lw   t0, 0(a0)
    sw   t0, 0(a1)
    addi a0, a0, 4
    addi a1, a1, 4
    j    1b

    // nolkan .bss
2:  la   a1, _bss_start
    la   a2, _bss_end
3:  bgeu a1, a2, 4f
    sw   zero, 0(a1)
    addi a1, a1, 4
    j    3b

4:  call main
5:  j    5b
