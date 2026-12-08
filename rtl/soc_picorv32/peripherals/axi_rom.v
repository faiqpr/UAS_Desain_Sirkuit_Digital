`timescale 1ns / 1ps
// =============================================================================
// axi_rom.v
// ROM program (instruksi PicoRV32) dengan antarmuka AXI4-Lite slave.
//   * Isi ROM dimuat dari file hex (satu word 32-bit per baris) lewat $readmemh.
//   * Baca sinkron (data ter-register) supaya Yosys memetakan ke Block RAM
//     (EBR / SB_RAM40_4K) iCE40, bukan flip-flop.
//   * Tulis ke ROM tidak mengubah isi dan dijawab SLVERR.
// =============================================================================
`ifndef FIRMWARE_HEX
`define FIRMWARE_HEX "firmware.hex"
`endif

module axi_rom #(
    parameter integer ADDR_WIDTH = 32,
    parameter integer DATA_WIDTH = 32,
    parameter integer MEM_WORDS  = 1024,            // 1024 x 32 bit = 4 KB
    parameter         INIT_FILE  = `FIRMWARE_HEX
) (
    input                       clk,
    input                       rst_n,

    // write address
    input                       s_axi_awvalid,
    output                      s_axi_awready,
    input  [ADDR_WIDTH-1:0]     s_axi_awaddr,
    // write data
    input                       s_axi_wvalid,
    output                      s_axi_wready,
    input  [DATA_WIDTH-1:0]     s_axi_wdata,
    input  [DATA_WIDTH/8-1:0]   s_axi_wstrb,
    // write response
    output reg                  s_axi_bvalid,
    input                       s_axi_bready,
    output [1:0]                s_axi_bresp,
    // read address
    input                       s_axi_arvalid,
    output                      s_axi_arready,
    input  [ADDR_WIDTH-1:0]     s_axi_araddr,
    // read data
    output reg                  s_axi_rvalid,
    input                       s_axi_rready,
    output reg [DATA_WIDTH-1:0] s_axi_rdata,
    output [1:0]                s_axi_rresp
);

    localparam integer AW = $clog2(MEM_WORDS);

    reg [DATA_WIDTH-1:0] mem [0:MEM_WORDS-1];

    initial begin
        $readmemh(INIT_FILE, mem);
    end

    // ---------------- read channel ----------------
    wire ar_hs = s_axi_arvalid && s_axi_arready;
    assign s_axi_arready = !s_axi_rvalid;
    assign s_axi_rresp   = 2'b00;                   // OKAY

    always @(posedge clk) begin                     // port baca BRAM
        if (ar_hs)
            s_axi_rdata <= mem[s_axi_araddr[AW+1:2]];
    end

    always @(posedge clk) begin
        if (!rst_n)
            s_axi_rvalid <= 1'b0;
        else if (ar_hs)
            s_axi_rvalid <= 1'b1;
        else if (s_axi_rready)
            s_axi_rvalid <= 1'b0;
    end

    // ---------------- write channel (ditolak) ----------------
    wire wr_go = s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid;
    assign s_axi_awready = wr_go;
    assign s_axi_wready  = wr_go;
    assign s_axi_bresp   = 2'b10;                   // SLVERR: ROM read-only

    always @(posedge clk) begin
        if (!rst_n)
            s_axi_bvalid <= 1'b0;
        else if (wr_go)
            s_axi_bvalid <= 1'b1;
        else if (s_axi_bready)
            s_axi_bvalid <= 1'b0;
    end

endmodule
