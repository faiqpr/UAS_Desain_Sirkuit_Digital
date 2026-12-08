`timescale 1ns / 1ps
// =============================================================================
// axi_ram.v
// RAM data (stack, variabel) dengan antarmuka AXI4-Lite slave.
//   * Mendukung byte-enable (WSTRB) untuk instruksi sb/sh/sw.
//   * Baca sinkron supaya dipetakan ke Block RAM (EBR) iCE40.
// =============================================================================
module axi_ram #(
    parameter integer ADDR_WIDTH = 32,
    parameter integer DATA_WIDTH = 32,
    parameter integer MEM_WORDS  = 1024             // 1024 x 32 bit = 4 KB
) (
    input                       clk,
    input                       rst_n,

    input                       s_axi_awvalid,
    output                      s_axi_awready,
    input  [ADDR_WIDTH-1:0]     s_axi_awaddr,
    input                       s_axi_wvalid,
    output                      s_axi_wready,
    input  [DATA_WIDTH-1:0]     s_axi_wdata,
    input  [DATA_WIDTH/8-1:0]   s_axi_wstrb,
    output reg                  s_axi_bvalid,
    input                       s_axi_bready,
    output [1:0]                s_axi_bresp,
    input                       s_axi_arvalid,
    output                      s_axi_arready,
    input  [ADDR_WIDTH-1:0]     s_axi_araddr,
    output reg                  s_axi_rvalid,
    input                       s_axi_rready,
    output reg [DATA_WIDTH-1:0] s_axi_rdata,
    output [1:0]                s_axi_rresp
);

    localparam integer AW = $clog2(MEM_WORDS);

    reg [DATA_WIDTH-1:0] mem [0:MEM_WORDS-1];

    // ---------------- write channel ----------------
    // AW dan W diterima bersamaan (PicoRV32 selalu mengirim keduanya serentak).
    wire wr_go = s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid;
    assign s_axi_awready = wr_go;
    assign s_axi_wready  = wr_go;
    assign s_axi_bresp   = 2'b00;

    wire [AW-1:0] wr_idx = s_axi_awaddr[AW+1:2];

    always @(posedge clk) begin                     // port tulis BRAM
        if (wr_go) begin
            if (s_axi_wstrb[0]) mem[wr_idx][ 7: 0] <= s_axi_wdata[ 7: 0];
            if (s_axi_wstrb[1]) mem[wr_idx][15: 8] <= s_axi_wdata[15: 8];
            if (s_axi_wstrb[2]) mem[wr_idx][23:16] <= s_axi_wdata[23:16];
            if (s_axi_wstrb[3]) mem[wr_idx][31:24] <= s_axi_wdata[31:24];
        end
    end

    always @(posedge clk) begin
        if (!rst_n)
            s_axi_bvalid <= 1'b0;
        else if (wr_go)
            s_axi_bvalid <= 1'b1;
        else if (s_axi_bready)
            s_axi_bvalid <= 1'b0;
    end

    // ---------------- read channel ----------------
    wire ar_hs = s_axi_arvalid && s_axi_arready;
    assign s_axi_arready = !s_axi_rvalid;
    assign s_axi_rresp   = 2'b00;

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

endmodule
