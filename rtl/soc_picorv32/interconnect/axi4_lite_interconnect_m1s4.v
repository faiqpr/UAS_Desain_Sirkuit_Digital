`timescale 1ns / 1ps
// =============================================================================
// axi4_lite_interconnect_m1s4.v
// AXI4-Lite interconnect: 1 master (m0) -> 4 slave (s0..s3)
//
//   m0 : PicoRV32 (bus_picorv32)
//   s0 : ROM      (bus_rom)     0x0000_0000 - 0x0000_FFFF
//   s1 : RAM      (bus_ram)     0x0001_0000 - 0x0001_FFFF
//   s2 : GPIO     (bus_gpio)    0x0002_0000 - 0x0002_FFFF
//   s3 : TM1638   (bus_tm1638)  0x0003_0000 - 0x0003_FFFF
//
// Cara kerja:
//   * Satu transaksi dilayani pada satu waktu (cukup untuk PicoRV32 yang
//     memang hanya mengeluarkan satu akses memori sekaligus).
//   * Di state IDLE alamat didekode (read diprioritaskan), slave terpilih
//     disimpan di sel_reg lalu semua kanal AXI diteruskan ke slave tersebut
//     sampai respons (B atau R) selesai di-handshake.
//   * Alamat yang diteruskan ke slave sudah dikurangi base address-nya
//     (slave cukup melihat offset).
//   * Alamat yang tidak terpetakan dijawab DECERR oleh responder internal,
//     sehingga bus tidak pernah macet (deadlock).
// =============================================================================
module axi4_lite_interconnect_m1s4 #(
    parameter ADDR_WIDTH    = 32,
    parameter DATA_WIDTH    = 32,

    parameter [ADDR_WIDTH-1:0] LOW_ADDR0  = 32'h0000_0000,
    parameter [ADDR_WIDTH-1:0] HIGH_ADDR0 = 32'h0000_FFFF,
    parameter [ADDR_WIDTH-1:0] LOW_ADDR1  = 32'h0001_0000,
    parameter [ADDR_WIDTH-1:0] HIGH_ADDR1 = 32'h0001_FFFF,
    parameter [ADDR_WIDTH-1:0] LOW_ADDR2  = 32'h0002_0000,
    parameter [ADDR_WIDTH-1:0] HIGH_ADDR2 = 32'h0002_FFFF,
    parameter [ADDR_WIDTH-1:0] LOW_ADDR3  = 32'h0003_0000,
    parameter [ADDR_WIDTH-1:0] HIGH_ADDR3 = 32'h0003_FFFF
) (
    input                           iCLK,
    input                           iRST,       // aktif rendah

    // ---------------- master 0 (dari PicoRV32) ----------------
    input                           m0_AWVALID,
    input   [ADDR_WIDTH-1:0]        m0_AWADDR,
    output                          m0_AWREADY,
    input                           m0_WVALID,
    input   [(DATA_WIDTH/8)-1:0]    m0_WSTRB,
    input   [DATA_WIDTH-1:0]        m0_WDATA,
    output                          m0_WREADY,
    input                           m0_BREADY,
    output                          m0_BVALID,
    output  [1:0]                   m0_BRESP,
    input                           m0_ARVALID,
    input   [ADDR_WIDTH-1:0]        m0_ARADDR,
    output                          m0_ARREADY,
    input                           m0_RREADY,
    output                          m0_RVALID,
    output  [1:0]                   m0_RRESP,
    output  [DATA_WIDTH-1:0]        m0_RDATA,

    // ---------------- slave 0 (ROM) ----------------
    input                           s0_AWREADY,
    output                          s0_AWVALID,
    output  [ADDR_WIDTH-1:0]        s0_AWADDR,
    input                           s0_WREADY,
    output                          s0_WVALID,
    output  [(DATA_WIDTH/8)-1:0]    s0_WSTRB,
    output  [DATA_WIDTH-1:0]        s0_WDATA,
    input                           s0_BVALID,
    input   [1:0]                   s0_BRESP,
    output                          s0_BREADY,
    input                           s0_ARREADY,
    output                          s0_ARVALID,
    output  [ADDR_WIDTH-1:0]        s0_ARADDR,
    input                           s0_RVALID,
    input   [1:0]                   s0_RRESP,
    input   [DATA_WIDTH-1:0]        s0_RDATA,
    output                          s0_RREADY,

    // ---------------- slave 1 (RAM) ----------------
    input                           s1_AWREADY,
    output                          s1_AWVALID,
    output  [ADDR_WIDTH-1:0]        s1_AWADDR,
    input                           s1_WREADY,
    output                          s1_WVALID,
    output  [(DATA_WIDTH/8)-1:0]    s1_WSTRB,
    output  [DATA_WIDTH-1:0]        s1_WDATA,
    input                           s1_BVALID,
    input   [1:0]                   s1_BRESP,
    output                          s1_BREADY,
    input                           s1_ARREADY,
    output                          s1_ARVALID,
    output  [ADDR_WIDTH-1:0]        s1_ARADDR,
    input                           s1_RVALID,
    input   [1:0]                   s1_RRESP,
    input   [DATA_WIDTH-1:0]        s1_RDATA,
    output                          s1_RREADY,

    // ---------------- slave 2 (GPIO) ----------------
    input                           s2_AWREADY,
    output                          s2_AWVALID,
    output  [ADDR_WIDTH-1:0]        s2_AWADDR,
    input                           s2_WREADY,
    output                          s2_WVALID,
    output  [(DATA_WIDTH/8)-1:0]    s2_WSTRB,
    output  [DATA_WIDTH-1:0]        s2_WDATA,
    input                           s2_BVALID,
    input   [1:0]                   s2_BRESP,
    output                          s2_BREADY,
    input                           s2_ARREADY,
    output                          s2_ARVALID,
    output  [ADDR_WIDTH-1:0]        s2_ARADDR,
    input                           s2_RVALID,
    input   [1:0]                   s2_RRESP,
    input   [DATA_WIDTH-1:0]        s2_RDATA,
    output                          s2_RREADY,

    // ---------------- slave 3 (TM1638) ----------------
    input                           s3_AWREADY,
    output                          s3_AWVALID,
    output  [ADDR_WIDTH-1:0]        s3_AWADDR,
    input                           s3_WREADY,
    output                          s3_WVALID,
    output  [(DATA_WIDTH/8)-1:0]    s3_WSTRB,
    output  [DATA_WIDTH-1:0]        s3_WDATA,
    input                           s3_BVALID,
    input   [1:0]                   s3_BRESP,
    output                          s3_BREADY,
    input                           s3_ARREADY,
    output                          s3_ARVALID,
    output  [ADDR_WIDTH-1:0]        s3_ARADDR,
    input                           s3_RVALID,
    input   [1:0]                   s3_RRESP,
    input   [DATA_WIDTH-1:0]        s3_RDATA,
    output                          s3_RREADY
);

    localparam [1:0] ST_IDLE  = 2'd0,
                     ST_WRITE = 2'd1,
                     ST_READ  = 2'd2;

    localparam [2:0] SEL_S0  = 3'd0,
                     SEL_S1  = 3'd1,
                     SEL_S2  = 3'd2,
                     SEL_S3  = 3'd3,
                     SEL_ERR = 3'd4;    // alamat tidak terpetakan

    localparam [1:0] RESP_DECERR = 2'b11;

    // ------------------------------------------------------------------
    // Address decoder
    // ------------------------------------------------------------------
    function [2:0] decode;
        input [ADDR_WIDTH-1:0] addr;
        begin
            if      (addr >= LOW_ADDR0 && addr <= HIGH_ADDR0) decode = SEL_S0;
            else if (addr >= LOW_ADDR1 && addr <= HIGH_ADDR1) decode = SEL_S1;
            else if (addr >= LOW_ADDR2 && addr <= HIGH_ADDR2) decode = SEL_S2;
            else if (addr >= LOW_ADDR3 && addr <= HIGH_ADDR3) decode = SEL_S3;
            else                                              decode = SEL_ERR;
        end
    endfunction

    function [ADDR_WIDTH-1:0] base_of;
        input [2:0] sel;
        begin
            case (sel)
                SEL_S0:  base_of = LOW_ADDR0;
                SEL_S1:  base_of = LOW_ADDR1;
                SEL_S2:  base_of = LOW_ADDR2;
                SEL_S3:  base_of = LOW_ADDR3;
                default: base_of = {ADDR_WIDTH{1'b0}};
            endcase
        end
    endfunction

    reg [1:0] state;
    reg [2:0] sel_reg;

    // responder DECERR internal
    reg err_aw_done, err_w_done, err_bvalid;
    reg err_rvalid;

    wire wr_act = (state == ST_WRITE);
    wire rd_act = (state == ST_READ);

    // ------------------------------------------------------------------
    // FSM
    // ------------------------------------------------------------------
    always @(posedge iCLK) begin
        if (!iRST) begin
            state       <= ST_IDLE;
            sel_reg     <= SEL_ERR;
            err_aw_done <= 1'b0;
            err_w_done  <= 1'b0;
            err_bvalid  <= 1'b0;
            err_rvalid  <= 1'b0;
        end else begin
            case (state)
                ST_IDLE: begin
                    err_aw_done <= 1'b0;
                    err_w_done  <= 1'b0;
                    err_bvalid  <= 1'b0;
                    err_rvalid  <= 1'b0;
                    if (m0_ARVALID) begin
                        sel_reg <= decode(m0_ARADDR);
                        state   <= ST_READ;
                    end else if (m0_AWVALID) begin
                        sel_reg <= decode(m0_AWADDR);
                        state   <= ST_WRITE;
                    end
                end

                ST_WRITE: begin
                    if (sel_reg == SEL_ERR) begin
                        if (m0_AWVALID && m0_AWREADY) err_aw_done <= 1'b1;
                        if (m0_WVALID  && m0_WREADY)  err_w_done  <= 1'b1;
                        if ((err_aw_done || (m0_AWVALID && m0_AWREADY)) &&
                            (err_w_done  || (m0_WVALID  && m0_WREADY)) && !err_bvalid)
                            err_bvalid <= 1'b1;
                    end
                    if (m0_BVALID && m0_BREADY)
                        state <= ST_IDLE;
                end

                ST_READ: begin
                    if (sel_reg == SEL_ERR) begin
                        if (m0_ARVALID && m0_ARREADY) err_rvalid <= 1'b1;
                    end
                    if (m0_RVALID && m0_RREADY)
                        state <= ST_IDLE;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

    // ------------------------------------------------------------------
    // Kanal ke slave (hanya slave terpilih yang melihat VALID/READY)
    // ------------------------------------------------------------------
    wire [ADDR_WIDTH-1:0] aw_off = m0_AWADDR - base_of(sel_reg);
    wire [ADDR_WIDTH-1:0] ar_off = m0_ARADDR - base_of(sel_reg);

    // slave 0
    assign s0_AWVALID = wr_act && (sel_reg == SEL_S0) && m0_AWVALID;
    assign s0_WVALID  = wr_act && (sel_reg == SEL_S0) && m0_WVALID;
    assign s0_BREADY  = wr_act && (sel_reg == SEL_S0) && m0_BREADY;
    assign s0_ARVALID = rd_act && (sel_reg == SEL_S0) && m0_ARVALID;
    assign s0_RREADY  = rd_act && (sel_reg == SEL_S0) && m0_RREADY;
    assign s0_AWADDR  = aw_off;
    assign s0_ARADDR  = ar_off;
    assign s0_WDATA   = m0_WDATA;
    assign s0_WSTRB   = m0_WSTRB;

    // slave 1
    assign s1_AWVALID = wr_act && (sel_reg == SEL_S1) && m0_AWVALID;
    assign s1_WVALID  = wr_act && (sel_reg == SEL_S1) && m0_WVALID;
    assign s1_BREADY  = wr_act && (sel_reg == SEL_S1) && m0_BREADY;
    assign s1_ARVALID = rd_act && (sel_reg == SEL_S1) && m0_ARVALID;
    assign s1_RREADY  = rd_act && (sel_reg == SEL_S1) && m0_RREADY;
    assign s1_AWADDR  = aw_off;
    assign s1_ARADDR  = ar_off;
    assign s1_WDATA   = m0_WDATA;
    assign s1_WSTRB   = m0_WSTRB;

    // slave 2
    assign s2_AWVALID = wr_act && (sel_reg == SEL_S2) && m0_AWVALID;
    assign s2_WVALID  = wr_act && (sel_reg == SEL_S2) && m0_WVALID;
    assign s2_BREADY  = wr_act && (sel_reg == SEL_S2) && m0_BREADY;
    assign s2_ARVALID = rd_act && (sel_reg == SEL_S2) && m0_ARVALID;
    assign s2_RREADY  = rd_act && (sel_reg == SEL_S2) && m0_RREADY;
    assign s2_AWADDR  = aw_off;
    assign s2_ARADDR  = ar_off;
    assign s2_WDATA   = m0_WDATA;
    assign s2_WSTRB   = m0_WSTRB;

    // slave 3
    assign s3_AWVALID = wr_act && (sel_reg == SEL_S3) && m0_AWVALID;
    assign s3_WVALID  = wr_act && (sel_reg == SEL_S3) && m0_WVALID;
    assign s3_BREADY  = wr_act && (sel_reg == SEL_S3) && m0_BREADY;
    assign s3_ARVALID = rd_act && (sel_reg == SEL_S3) && m0_ARVALID;
    assign s3_RREADY  = rd_act && (sel_reg == SEL_S3) && m0_RREADY;
    assign s3_AWADDR  = aw_off;
    assign s3_ARADDR  = ar_off;
    assign s3_WDATA   = m0_WDATA;
    assign s3_WSTRB   = m0_WSTRB;

    // ------------------------------------------------------------------
    // Kanal balik ke master (multiplexer berdasarkan sel_reg)
    // ------------------------------------------------------------------
    reg                  awready_mux, wready_mux, bvalid_mux;
    reg [1:0]            bresp_mux;
    reg                  arready_mux, rvalid_mux;
    reg [1:0]            rresp_mux;
    reg [DATA_WIDTH-1:0] rdata_mux;

    always @(*) begin
        case (sel_reg)
            SEL_S0: begin
                awready_mux = s0_AWREADY; wready_mux = s0_WREADY;
                bvalid_mux  = s0_BVALID;  bresp_mux  = s0_BRESP;
                arready_mux = s0_ARREADY; rvalid_mux = s0_RVALID;
                rresp_mux   = s0_RRESP;   rdata_mux  = s0_RDATA;
            end
            SEL_S1: begin
                awready_mux = s1_AWREADY; wready_mux = s1_WREADY;
                bvalid_mux  = s1_BVALID;  bresp_mux  = s1_BRESP;
                arready_mux = s1_ARREADY; rvalid_mux = s1_RVALID;
                rresp_mux   = s1_RRESP;   rdata_mux  = s1_RDATA;
            end
            SEL_S2: begin
                awready_mux = s2_AWREADY; wready_mux = s2_WREADY;
                bvalid_mux  = s2_BVALID;  bresp_mux  = s2_BRESP;
                arready_mux = s2_ARREADY; rvalid_mux = s2_RVALID;
                rresp_mux   = s2_RRESP;   rdata_mux  = s2_RDATA;
            end
            SEL_S3: begin
                awready_mux = s3_AWREADY; wready_mux = s3_WREADY;
                bvalid_mux  = s3_BVALID;  bresp_mux  = s3_BRESP;
                arready_mux = s3_ARREADY; rvalid_mux = s3_RVALID;
                rresp_mux   = s3_RRESP;   rdata_mux  = s3_RDATA;
            end
            default: begin  // responder DECERR
                awready_mux = !err_aw_done; wready_mux = !err_w_done;
                bvalid_mux  = err_bvalid;   bresp_mux  = RESP_DECERR;
                arready_mux = !err_rvalid;  rvalid_mux = err_rvalid;
                rresp_mux   = RESP_DECERR;  rdata_mux  = {DATA_WIDTH{1'b0}};
            end
        endcase
    end

    assign m0_AWREADY = wr_act && awready_mux;
    assign m0_WREADY  = wr_act && wready_mux;
    assign m0_BVALID  = wr_act && bvalid_mux;
    assign m0_BRESP   = bresp_mux;
    assign m0_ARREADY = rd_act && arready_mux;
    assign m0_RVALID  = rd_act && rvalid_mux;
    assign m0_RRESP   = rresp_mux;
    assign m0_RDATA   = rdata_mux;

endmodule
