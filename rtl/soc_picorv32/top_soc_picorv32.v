`timescale 1ns / 1ps
// =============================================================================
// top_soc_picorv32.v
// Top level SoC PicoRV32 (Project UAS Desain Sirkuit Digital)
//
//                    +-----------+
//                    | PicoRV32  |  (picorv32_axi, RV32I)
//                    +-----m0----+
//                          | bus_picorv32
//          +---------------s0----------------------+
//          |   AXI4-Lite Interconnect (1M x 4S)    |
//          +---m0--------m1--------m2--------m3----+
//              |bus_rom  |bus_ram  |bus_gpio |bus_tm1638
//            ROM 4KB   RAM 4KB    GPIO 16b  TM1638 LED&KEY
//
// Peta memori:
//   0x0000_0000  ROM    (program, firmware.hex)
//   0x0001_0000  RAM    (data + stack, stack top = 0x0001_1000)
//   0x0002_0000  GPIO
//   0x0003_0000  TM1638
//
// Pemetaan GPIO 16-bit:
//   gpio[7:0]   <-> pin PMOD (dua arah, arah diatur register GPIO_DIR)
//   gpio[10:8]  ->  LED RGB onboard {B,G,R} (1 = menyala)
//   gpio[13:11] <-  saklar sw[2:0]
//   gpio[15:14]     tidak dipakai
// =============================================================================
module top_soc_picorv32 #(
    parameter integer TM_CLK_HALF  = 12,      // CLK TM1638 = 12 MHz / 24 = 500 kHz
    parameter integer TM_FRAME_GAP = 12000    // refresh display tiap ~1 ms
) (
    input        clk,       // 12 MHz (iCESugar v1.5)
    input        rst_n,     // reset aktif rendah

    inout  [7:0] gpio,      // PMOD GPIO
    output       led_r,     // LED RGB onboard (aktif rendah)
    output       led_g,
    output       led_b,
    input  [2:0] sw,

    output       tm_cs,     // TM1638 STB
    output       tm_clk,    // TM1638 CLK
    inout        tm_dio     // TM1638 DIO
);

    // -------------------------------------------------------------------------
    // Reset: power-on reset internal + tombol/saklar rst_n (disinkronkan)
    // -------------------------------------------------------------------------
    reg [7:0] por_cnt = 8'd0;
    reg [1:0] rst_sync = 2'b00;
    wire      por_done = &por_cnt;

    always @(posedge clk) begin
        if (!por_done) por_cnt <= por_cnt + 8'd1;
        rst_sync <= {rst_sync[0], rst_n & por_done};
    end

    wire resetn = rst_sync[1];

    // -------------------------------------------------------------------------
    // Sinyal bus AXI4-Lite
    // -------------------------------------------------------------------------
    // bus_picorv32 (CPU -> interconnect)
    wire        cpu_awvalid, cpu_awready;  wire [31:0] cpu_awaddr;  wire [2:0] cpu_awprot;
    wire        cpu_wvalid,  cpu_wready;   wire [31:0] cpu_wdata;   wire [3:0] cpu_wstrb;
    wire        cpu_bvalid,  cpu_bready;   wire [1:0]  cpu_bresp;
    wire        cpu_arvalid, cpu_arready;  wire [31:0] cpu_araddr;  wire [2:0] cpu_arprot;
    wire        cpu_rvalid,  cpu_rready;   wire [31:0] cpu_rdata;   wire [1:0] cpu_rresp;

    // bus_rom
    wire        rom_awvalid, rom_awready;  wire [31:0] rom_awaddr;
    wire        rom_wvalid,  rom_wready;   wire [31:0] rom_wdata;   wire [3:0] rom_wstrb;
    wire        rom_bvalid,  rom_bready;   wire [1:0]  rom_bresp;
    wire        rom_arvalid, rom_arready;  wire [31:0] rom_araddr;
    wire        rom_rvalid,  rom_rready;   wire [31:0] rom_rdata;   wire [1:0] rom_rresp;

    // bus_ram
    wire        ram_awvalid, ram_awready;  wire [31:0] ram_awaddr;
    wire        ram_wvalid,  ram_wready;   wire [31:0] ram_wdata;   wire [3:0] ram_wstrb;
    wire        ram_bvalid,  ram_bready;   wire [1:0]  ram_bresp;
    wire        ram_arvalid, ram_arready;  wire [31:0] ram_araddr;
    wire        ram_rvalid,  ram_rready;   wire [31:0] ram_rdata;   wire [1:0] ram_rresp;

    // bus_gpio
    wire        gpio_awvalid, gpio_awready; wire [31:0] gpio_awaddr;
    wire        gpio_wvalid,  gpio_wready;  wire [31:0] gpio_wdata;  wire [3:0] gpio_wstrb;
    wire        gpio_bvalid,  gpio_bready;  wire [1:0]  gpio_bresp;
    wire        gpio_arvalid, gpio_arready; wire [31:0] gpio_araddr;
    wire        gpio_rvalid,  gpio_rready;  wire [31:0] gpio_rdata;  wire [1:0] gpio_rresp;

    // bus_tm1638
    wire        tm_awvalid, tm_awready;    wire [31:0] tm_awaddr;
    wire        tm_wvalid,  tm_wready;     wire [31:0] tm_wdata;    wire [3:0] tm_wstrb;
    wire        tm_bvalid,  tm_bready;     wire [1:0]  tm_bresp;
    wire        tm_arvalid, tm_arready;    wire [31:0] tm_araddr;
    wire        tm_rvalid,  tm_rready;     wire [31:0] tm_rdata;    wire [1:0] tm_rresp;

    // -------------------------------------------------------------------------
    // (1) Prosesor PicoRV32 (master m0)
    // -------------------------------------------------------------------------
    wire        cpu_trap;

    picorv32_axi #(
        .ENABLE_COUNTERS     (1),
        .ENABLE_COUNTERS64   (0),
        .ENABLE_REGS_16_31   (1),
        .ENABLE_REGS_DUALPORT(1),
        .TWO_STAGE_SHIFT     (1),
        .BARREL_SHIFTER      (0),
        .COMPRESSED_ISA      (0),
        .CATCH_MISALIGN      (1),
        .CATCH_ILLINSN       (1),
        .ENABLE_MUL          (0),
        .ENABLE_DIV          (0),
        .ENABLE_IRQ          (0),
        .PROGADDR_RESET      (32'h0000_0000),
        .STACKADDR           (32'h0001_1000)
    ) u_picorv32 (
        .clk            (clk),
        .resetn         (resetn),
        .trap           (cpu_trap),
        .mem_axi_awvalid(cpu_awvalid),
        .mem_axi_awready(cpu_awready),
        .mem_axi_awaddr (cpu_awaddr),
        .mem_axi_awprot (cpu_awprot),
        .mem_axi_wvalid (cpu_wvalid),
        .mem_axi_wready (cpu_wready),
        .mem_axi_wdata  (cpu_wdata),
        .mem_axi_wstrb  (cpu_wstrb),
        .mem_axi_bvalid (cpu_bvalid),
        .mem_axi_bready (cpu_bready),
        .mem_axi_arvalid(cpu_arvalid),
        .mem_axi_arready(cpu_arready),
        .mem_axi_araddr (cpu_araddr),
        .mem_axi_arprot (cpu_arprot),
        .mem_axi_rvalid (cpu_rvalid),
        .mem_axi_rready (cpu_rready),
        .mem_axi_rdata  (cpu_rdata),
        .irq            (32'h0),
        .eoi            (),
        .trace_valid    (),
        .trace_data     ()
    );

    // -------------------------------------------------------------------------
    // (2) AXI4-Lite interconnect 1 master x 4 slave
    // -------------------------------------------------------------------------
    axi4_lite_interconnect_m1s4 #(
        .LOW_ADDR0 (32'h0000_0000), .HIGH_ADDR0 (32'h0000_FFFF),
        .LOW_ADDR1 (32'h0001_0000), .HIGH_ADDR1 (32'h0001_FFFF),
        .LOW_ADDR2 (32'h0002_0000), .HIGH_ADDR2 (32'h0002_FFFF),
        .LOW_ADDR3 (32'h0003_0000), .HIGH_ADDR3 (32'h0003_FFFF)
    ) u_interconnect (
        .iCLK(clk), .iRST(resetn),
        // s0 <- bus_picorv32
        .m0_AWVALID(cpu_awvalid), .m0_AWADDR(cpu_awaddr), .m0_AWREADY(cpu_awready),
        .m0_WVALID (cpu_wvalid),  .m0_WSTRB (cpu_wstrb),  .m0_WDATA  (cpu_wdata), .m0_WREADY(cpu_wready),
        .m0_BREADY (cpu_bready),  .m0_BVALID(cpu_bvalid), .m0_BRESP  (cpu_bresp),
        .m0_ARVALID(cpu_arvalid), .m0_ARADDR(cpu_araddr), .m0_ARREADY(cpu_arready),
        .m0_RREADY (cpu_rready),  .m0_RVALID(cpu_rvalid), .m0_RRESP  (cpu_rresp), .m0_RDATA(cpu_rdata),
        // m0 -> bus_rom
        .s0_AWREADY(rom_awready), .s0_AWVALID(rom_awvalid), .s0_AWADDR(rom_awaddr),
        .s0_WREADY (rom_wready),  .s0_WVALID (rom_wvalid),  .s0_WSTRB (rom_wstrb), .s0_WDATA(rom_wdata),
        .s0_BVALID (rom_bvalid),  .s0_BRESP  (rom_bresp),   .s0_BREADY(rom_bready),
        .s0_ARREADY(rom_arready), .s0_ARVALID(rom_arvalid), .s0_ARADDR(rom_araddr),
        .s0_RVALID (rom_rvalid),  .s0_RRESP  (rom_rresp),   .s0_RDATA (rom_rdata), .s0_RREADY(rom_rready),
        // m1 -> bus_ram
        .s1_AWREADY(ram_awready), .s1_AWVALID(ram_awvalid), .s1_AWADDR(ram_awaddr),
        .s1_WREADY (ram_wready),  .s1_WVALID (ram_wvalid),  .s1_WSTRB (ram_wstrb), .s1_WDATA(ram_wdata),
        .s1_BVALID (ram_bvalid),  .s1_BRESP  (ram_bresp),   .s1_BREADY(ram_bready),
        .s1_ARREADY(ram_arready), .s1_ARVALID(ram_arvalid), .s1_ARADDR(ram_araddr),
        .s1_RVALID (ram_rvalid),  .s1_RRESP  (ram_rresp),   .s1_RDATA (ram_rdata), .s1_RREADY(ram_rready),
        // m2 -> bus_gpio
        .s2_AWREADY(gpio_awready), .s2_AWVALID(gpio_awvalid), .s2_AWADDR(gpio_awaddr),
        .s2_WREADY (gpio_wready),  .s2_WVALID (gpio_wvalid),  .s2_WSTRB (gpio_wstrb), .s2_WDATA(gpio_wdata),
        .s2_BVALID (gpio_bvalid),  .s2_BRESP  (gpio_bresp),   .s2_BREADY(gpio_bready),
        .s2_ARREADY(gpio_arready), .s2_ARVALID(gpio_arvalid), .s2_ARADDR(gpio_araddr),
        .s2_RVALID (gpio_rvalid),  .s2_RRESP  (gpio_rresp),   .s2_RDATA (gpio_rdata), .s2_RREADY(gpio_rready),
        // m3 -> bus_tm1638
        .s3_AWREADY(tm_awready), .s3_AWVALID(tm_awvalid), .s3_AWADDR(tm_awaddr),
        .s3_WREADY (tm_wready),  .s3_WVALID (tm_wvalid),  .s3_WSTRB (tm_wstrb), .s3_WDATA(tm_wdata),
        .s3_BVALID (tm_bvalid),  .s3_BRESP  (tm_bresp),   .s3_BREADY(tm_bready),
        .s3_ARREADY(tm_arready), .s3_ARVALID(tm_arvalid), .s3_ARADDR(tm_araddr),
        .s3_RVALID (tm_rvalid),  .s3_RRESP  (tm_rresp),   .s3_RDATA (tm_rdata), .s3_RREADY(tm_rready)
    );

    // -------------------------------------------------------------------------
    // (3) ROM
    // -------------------------------------------------------------------------
    axi_rom #(.MEM_WORDS(1024)) u_rom (
        .clk(clk), .rst_n(resetn),
        .s_axi_awvalid(rom_awvalid), .s_axi_awready(rom_awready), .s_axi_awaddr(rom_awaddr),
        .s_axi_wvalid (rom_wvalid),  .s_axi_wready (rom_wready),  .s_axi_wdata (rom_wdata), .s_axi_wstrb(rom_wstrb),
        .s_axi_bvalid (rom_bvalid),  .s_axi_bready (rom_bready),  .s_axi_bresp (rom_bresp),
        .s_axi_arvalid(rom_arvalid), .s_axi_arready(rom_arready), .s_axi_araddr(rom_araddr),
        .s_axi_rvalid (rom_rvalid),  .s_axi_rready (rom_rready),  .s_axi_rdata (rom_rdata), .s_axi_rresp(rom_rresp)
    );

    // -------------------------------------------------------------------------
    // (4) RAM
    // -------------------------------------------------------------------------
    axi_ram #(.MEM_WORDS(1024)) u_ram (
        .clk(clk), .rst_n(resetn),
        .s_axi_awvalid(ram_awvalid), .s_axi_awready(ram_awready), .s_axi_awaddr(ram_awaddr),
        .s_axi_wvalid (ram_wvalid),  .s_axi_wready (ram_wready),  .s_axi_wdata (ram_wdata), .s_axi_wstrb(ram_wstrb),
        .s_axi_bvalid (ram_bvalid),  .s_axi_bready (ram_bready),  .s_axi_bresp (ram_bresp),
        .s_axi_arvalid(ram_arvalid), .s_axi_arready(ram_arready), .s_axi_araddr(ram_araddr),
        .s_axi_rvalid (ram_rvalid),  .s_axi_rready (ram_rready),  .s_axi_rdata (ram_rdata), .s_axi_rresp(ram_rresp)
    );

    // -------------------------------------------------------------------------
    // (5) GPIO
    // -------------------------------------------------------------------------
    wire [15:0] gpio_o, gpio_oe, gpio_i;

    axi_gpio #(.N_GPIO(16), .DIR_RESET(16'h0700)) u_gpio (
        .clk(clk), .rst_n(resetn),
        .s_axi_awvalid(gpio_awvalid), .s_axi_awready(gpio_awready), .s_axi_awaddr(gpio_awaddr),
        .s_axi_wvalid (gpio_wvalid),  .s_axi_wready (gpio_wready),  .s_axi_wdata (gpio_wdata), .s_axi_wstrb(gpio_wstrb),
        .s_axi_bvalid (gpio_bvalid),  .s_axi_bready (gpio_bready),  .s_axi_bresp (gpio_bresp),
        .s_axi_arvalid(gpio_arvalid), .s_axi_arready(gpio_arready), .s_axi_araddr(gpio_araddr),
        .s_axi_rvalid (gpio_rvalid),  .s_axi_rready (gpio_rready),  .s_axi_rdata (gpio_rdata), .s_axi_rresp(gpio_rresp),
        .gpio_o (gpio_o),
        .gpio_oe(gpio_oe),
        .gpio_i (gpio_i)
    );

    // buffer tri-state pin PMOD
    genvar gi;
    generate
        for (gi = 0; gi < 8; gi = gi + 1) begin : g_gpio_pin
            assign gpio[gi] = gpio_oe[gi] ? gpio_o[gi] : 1'bz;
        end
    endgenerate

    // LED RGB onboard aktif rendah
    assign led_r = ~(gpio_o[8]  & gpio_oe[8]);
    assign led_g = ~(gpio_o[9]  & gpio_oe[9]);
    assign led_b = ~(gpio_o[10] & gpio_oe[10]);

    assign gpio_i = {2'b00, sw, gpio_o[10:8], gpio};

    // -------------------------------------------------------------------------
    // (6) TM1638 LED&KEY controller
    // -------------------------------------------------------------------------
    wire tm_dio_o, tm_dio_oe, tm_dio_i;

    axi_tm1638 #(
        .CLK_HALF (TM_CLK_HALF),
        .FRAME_GAP(TM_FRAME_GAP)
    ) u_tm1638 (
        .clk(clk), .rst_n(resetn),
        .s_axi_awvalid(tm_awvalid), .s_axi_awready(tm_awready), .s_axi_awaddr(tm_awaddr),
        .s_axi_wvalid (tm_wvalid),  .s_axi_wready (tm_wready),  .s_axi_wdata (tm_wdata), .s_axi_wstrb(tm_wstrb),
        .s_axi_bvalid (tm_bvalid),  .s_axi_bready (tm_bready),  .s_axi_bresp (tm_bresp),
        .s_axi_arvalid(tm_arvalid), .s_axi_arready(tm_arready), .s_axi_araddr(tm_araddr),
        .s_axi_rvalid (tm_rvalid),  .s_axi_rready (tm_rready),  .s_axi_rdata (tm_rdata), .s_axi_rresp(tm_rresp),
        .tm_cs    (tm_cs),
        .tm_clk   (tm_clk),
        .tm_dio_o (tm_dio_o),
        .tm_dio_oe(tm_dio_oe),
        .tm_dio_i (tm_dio_i)
    );

    // DIO dua arah (pull-up diaktifkan di file .pcf)
    assign tm_dio   = tm_dio_oe ? tm_dio_o : 1'bz;
    assign tm_dio_i = tm_dio;

endmodule
