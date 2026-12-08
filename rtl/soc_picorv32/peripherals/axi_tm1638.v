`timescale 1ns / 1ps
// =============================================================================
// axi_tm1638.v
// LED&KEY controller TM1638 dengan antarmuka AXI4-Lite slave.
//
// Modul LED&KEY: 8 digit 7-segment, 8 LED, 8 tombol (S1..S8), dikendalikan
// lewat 3 kabel: STB (tm_cs), CLK (tm_clk), DIO (tm_dio, dua arah).
//
// Diadaptasi dari driver tm1638-verilog (Alan Garfield, Apache-2.0):
//   * tm1638.v      -> shifter byte LSB-first, clock idle HIGH, DIO dua arah
//   * demos/basic.v -> urutan perintah: baca tombol (0x42), mode tulis (0x40),
//                      alamat 0xC0 + 16 byte data, kontrol display (0x8X)
// Perubahan: urutan di atas dijalankan otomatis & terus-menerus oleh hardware,
// isi display/LED diambil dari register yang ditulis CPU lewat AXI, dan hasil
// scan tombol bisa dibaca CPU. CPU cukup menulis/membaca register biasa.
//
// Peta register (offset dari base TM1638 0x0003_0000):
//   0x00  CTRL    (RW) [3] display ON, [2:0] kecerahan 0..7 (reset = 0xF)
//   0x04  LEDS    (RW) [7:0] LED1..LED8 (bit0 = LED1 paling kiri)
//   0x08  KEYS    (RO) [7:0] tombol S1..S8 (1 = ditekan)
//   0x0C  STATUS  (RO) [31:16] jumlah frame refresh, [0] = 1 (ID sederhana)
//   0x10  DIGIT0  (RW) [7:0] segmen digit 1 (paling kiri), bit7 = titik (DP)
//   0x14  DIGIT1  ...
//   ...
//   0x2C  DIGIT7  (RW) segmen digit 8 (paling kanan)
//   Urutan bit segmen: {dp, g, f, e, d, c, b, a}
// =============================================================================
module axi_tm1638 #(
    parameter integer ADDR_WIDTH = 32,
    parameter integer DATA_WIDTH = 32,
    parameter integer CLK_HALF   = 12,      // 1/2 periode CLK TM1638 (siklus clk)
                                            // 12 MHz / (2*12) = 500 kHz
    parameter integer FRAME_GAP  = 12000    // jeda antar refresh (~1 ms @12 MHz)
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
    output reg [1:0]            s_axi_bresp,
    input                       s_axi_arvalid,
    output                      s_axi_arready,
    input  [ADDR_WIDTH-1:0]     s_axi_araddr,
    output reg                  s_axi_rvalid,
    input                       s_axi_rready,
    output reg [DATA_WIDTH-1:0] s_axi_rdata,
    output reg [1:0]            s_axi_rresp,

    // pin TM1638 (DIO dipisah jadi out/oe/in, tri-state di top level)
    output                      tm_cs,
    output                      tm_clk,
    output                      tm_dio_o,
    output                      tm_dio_oe,
    input                       tm_dio_i
);

    reg  [3:0]  ctrl_reg;
    reg  [7:0]  leds_reg;
    reg  [63:0] digits_reg;     // digit0 = [7:0] ... digit7 = [63:56]
    wire [7:0]  keys;
    wire        frame_tick;
    reg  [15:0] frame_cnt;

    // ---------------- write channel ----------------
    wire wr_go = s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid;
    assign s_axi_awready = wr_go;
    assign s_axi_wready  = wr_go;

    wire [7:0] wr_off  = s_axi_awaddr[7:0];
    wire [7:0] wr_doff = wr_off - 8'h10;        // offset relatif DIGIT0

    always @(posedge clk) begin
        if (!rst_n) begin
            ctrl_reg     <= 4'hF;           // display ON, kecerahan maksimum
            leds_reg     <= 8'h00;
            digits_reg   <= 64'h0;
            s_axi_bvalid <= 1'b0;
            s_axi_bresp  <= 2'b00;
        end else begin
            if (wr_go) begin
                s_axi_bvalid <= 1'b1;
                s_axi_bresp  <= 2'b00;
                if (wr_off == 8'h00) begin
                    if (s_axi_wstrb[0]) ctrl_reg <= s_axi_wdata[3:0];
                end else if (wr_off == 8'h04) begin
                    if (s_axi_wstrb[0]) leds_reg <= s_axi_wdata[7:0];
                end else if (wr_off >= 8'h10 && wr_off <= 8'h2C) begin
                    if (s_axi_wstrb[0]) digits_reg[wr_doff[4:2]*8 +: 8] <= s_axi_wdata[7:0];
                end else if (wr_off == 8'h08 || wr_off == 8'h0C) begin
                    s_axi_bresp <= 2'b10;   // register read-only
                end else begin
                    s_axi_bresp <= 2'b10;
                end
            end else if (s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end
        end
    end

    // ---------------- read channel ----------------
    wire ar_hs = s_axi_arvalid && s_axi_arready;
    assign s_axi_arready = !s_axi_rvalid;
    wire [7:0] rd_off  = s_axi_araddr[7:0];
    wire [7:0] rd_doff = rd_off - 8'h10;

    always @(posedge clk) begin
        if (!rst_n) begin
            s_axi_rvalid <= 1'b0;
            s_axi_rdata  <= {DATA_WIDTH{1'b0}};
            s_axi_rresp  <= 2'b00;
        end else if (ar_hs) begin
            s_axi_rvalid <= 1'b1;
            s_axi_rresp  <= 2'b00;
            if (rd_off == 8'h00)
                s_axi_rdata <= {28'h0, ctrl_reg};
            else if (rd_off == 8'h04)
                s_axi_rdata <= {24'h0, leds_reg};
            else if (rd_off == 8'h08)
                s_axi_rdata <= {24'h0, keys};
            else if (rd_off == 8'h0C)
                s_axi_rdata <= {frame_cnt, 16'h0001};
            else if (rd_off >= 8'h10 && rd_off <= 8'h2C)
                s_axi_rdata <= {24'h0, digits_reg[rd_doff[4:2]*8 +: 8]};
            else begin
                s_axi_rdata <= {DATA_WIDTH{1'b0}};
                s_axi_rresp <= 2'b10;
            end
        end else if (s_axi_rready) begin
            s_axi_rvalid <= 1'b0;
        end
    end

    always @(posedge clk) begin
        if (!rst_n)          frame_cnt <= 16'h0;
        else if (frame_tick) frame_cnt <= frame_cnt + 16'h1;
    end

    // ---------------- engine refresh TM1638 ----------------
    tm1638_engine #(
        .CLK_HALF  (CLK_HALF),
        .FRAME_GAP (FRAME_GAP)
    ) u_engine (
        .clk        (clk),
        .rst_n      (rst_n),
        .digits     (digits_reg),
        .leds       (leds_reg),
        .disp_ctrl  (ctrl_reg),
        .keys       (keys),
        .frame_tick (frame_tick),
        .tm_cs      (tm_cs),
        .tm_clk     (tm_clk),
        .dio_o      (tm_dio_o),
        .dio_oe     (tm_dio_oe),
        .dio_i      (tm_dio_i)
    );

endmodule


// =============================================================================
// tm1638_engine
// Menjalankan satu "frame" komunikasi TM1638 berulang-ulang:
//   1. STB=0, kirim 0x42 (baca tombol), lepas DIO, baca 4 byte, STB=1
//   2. STB=0, kirim 0x40 (tulis data, alamat auto-increment), STB=1
//   3. STB=0, kirim 0xC0 (alamat 0), kirim 16 byte {digit, led} x 8, STB=1
//   4. STB=0, kirim 0x80 | ctrl (display on/off + kecerahan), STB=1
//   5. tunggu FRAME_GAP siklus, ulangi.
// Byte dikirim LSB-first. CLK idle HIGH, TM1638 mengambil DIO di tepi naik
// CLK dan mengeluarkan data baca setelah tepi turun CLK.
// =============================================================================
module tm1638_engine #(
    parameter integer CLK_HALF  = 12,
    parameter integer FRAME_GAP = 12000
) (
    input             clk,
    input             rst_n,
    input      [63:0] digits,
    input      [7:0]  leds,
    input      [3:0]  disp_ctrl,
    output reg [7:0]  keys,
    output reg        frame_tick,
    output reg        tm_cs,
    output reg        tm_clk,
    output reg        dio_o,
    output reg        dio_oe,
    input             dio_i
);

    localparam [7:0] C_READ  = 8'h42,
                     C_WRITE = 8'h40,
                     C_ADDR0 = 8'hC0,
                     C_DISP  = 8'h80;

    localparam [1:0] ST_DECODE = 2'd0,
                     ST_SHIFT  = 2'd1,
                     ST_DELAY  = 2'd2;

    // step urutan perintah (lihat komentar di atas)
    localparam [5:0] SP_CS0_A   = 6'd0,
                     SP_TX_READ = 6'd1,
                     SP_TWAIT   = 6'd2,
                     SP_RX0     = 6'd3,     // 3..6 : baca 4 byte tombol
                     SP_CS1_A   = 6'd7,
                     SP_CS0_B   = 6'd8,
                     SP_TX_WR   = 6'd9,
                     SP_CS1_B   = 6'd10,
                     SP_CS0_C   = 6'd11,
                     SP_TX_ADDR = 6'd12,
                     SP_DATA0   = 6'd13,    // 13..28 : 16 byte data display
                     SP_CS1_C   = 6'd29,
                     SP_CS0_D   = 6'd30,
                     SP_TX_DISP = 6'd31,
                     SP_CS1_D   = 6'd32,
                     SP_GAP     = 6'd33;

    reg [1:0]  st;
    reg [5:0]  step;
    reg [15:0] cnt;
    reg [2:0]  bitn;
    reg        phase;       // 0 = CLK low, 1 = CLK high
    reg        rx_mode;
    reg [7:0]  sh;
    reg [31:0] keybuf;

    // byte data untuk step 13..28: genap = segmen digit, ganjil = LED
    wire [4:0] didx = step - SP_DATA0;
    wire [7:0] data_byte = didx[0] ? {7'b0, leds[didx[3:1]]}
                                   : digits[didx[3:1]*8 +: 8];

    reg [7:0] tx_byte;
    always @(*) begin
        case (step)
            SP_TX_READ: tx_byte = C_READ;
            SP_TX_WR:   tx_byte = C_WRITE;
            SP_TX_ADDR: tx_byte = C_ADDR0;
            SP_TX_DISP: tx_byte = C_DISP | {4'b0, disp_ctrl};
            default:    tx_byte = data_byte;
        endcase
    end

    // sinkronisasi DIO masuk (2 flip-flop) untuk mencegah metastabilitas
    reg [1:0] dio_sync;
    always @(posedge clk) dio_sync <= {dio_sync[0], dio_i};

    wire [7:0] rx_byte = {dio_sync[1], sh[7:1]};

    always @(posedge clk) begin
        if (!rst_n) begin
            st         <= ST_DELAY;
            cnt        <= 16'd100;
            step       <= SP_CS0_A;
            tm_cs      <= 1'b1;
            tm_clk     <= 1'b1;
            dio_o      <= 1'b1;
            dio_oe     <= 1'b0;
            bitn       <= 3'd0;
            phase      <= 1'b0;
            rx_mode    <= 1'b0;
            sh         <= 8'h00;
            keybuf     <= 32'h0;
            keys       <= 8'h00;
            frame_tick <= 1'b0;
        end else begin
            frame_tick <= 1'b0;

            case (st)
                // -------------------------------------------------------
                ST_DECODE: begin
                    case (step)
                        SP_CS0_A, SP_CS0_B, SP_CS0_C, SP_CS0_D: begin
                            tm_cs <= 1'b0;
                            cnt   <= CLK_HALF;
                            st    <= ST_DELAY;
                            step  <= step + 6'd1;
                        end

                        SP_CS1_A, SP_CS1_B, SP_CS1_C, SP_CS1_D: begin
                            tm_cs  <= 1'b1;
                            dio_oe <= 1'b0;
                            cnt    <= 2*CLK_HALF;
                            st     <= ST_DELAY;
                            step   <= step + 6'd1;
                            if (step == SP_CS1_A) begin
                                // pemetaan tombol modul LED&KEY:
                                // byte i bit0 -> S(i+1), byte i bit4 -> S(i+5)
                                keys <= {keybuf[28], keybuf[20], keybuf[12], keybuf[4],
                                         keybuf[24], keybuf[16], keybuf[8],  keybuf[0]};
                            end
                        end

                        SP_TWAIT: begin         // Twait >= 2 us sebelum baca
                            dio_oe <= 1'b0;
                            cnt    <= 4*CLK_HALF;
                            st     <= ST_DELAY;
                            step   <= step + 6'd1;
                        end

                        SP_RX0, SP_RX0+6'd1, SP_RX0+6'd2, SP_RX0+6'd3: begin
                            rx_mode <= 1'b1;
                            dio_oe  <= 1'b0;
                            sh      <= 8'h00;
                            bitn    <= 3'd0;
                            phase   <= 1'b0;
                            tm_clk  <= 1'b0;
                            cnt     <= CLK_HALF;
                            st      <= ST_SHIFT;
                        end

                        SP_GAP: begin
                            frame_tick <= 1'b1;
                            cnt        <= FRAME_GAP;
                            st         <= ST_DELAY;
                            step       <= SP_CS0_A;
                        end

                        default: begin          // semua step kirim byte
                            rx_mode <= 1'b0;
                            sh      <= tx_byte;
                            dio_o   <= tx_byte[0];
                            dio_oe  <= 1'b1;
                            bitn    <= 3'd0;
                            phase   <= 1'b0;
                            tm_clk  <= 1'b0;
                            cnt     <= CLK_HALF;
                            st      <= ST_SHIFT;
                        end
                    endcase
                end

                // -------------------------------------------------------
                ST_SHIFT: begin
                    if (cnt != 0) begin
                        cnt <= cnt - 16'd1;
                    end else if (!phase) begin
                        // akhir fase low -> tepi naik CLK (TM1638 sampling)
                        tm_clk <= 1'b1;
                        phase  <= 1'b1;
                        cnt    <= CLK_HALF;
                    end else begin
                        // akhir fase high
                        if (rx_mode)
                            sh <= rx_byte;
                        else
                            sh <= {1'b0, sh[7:1]};

                        if (bitn == 3'd7) begin
                            if (rx_mode)
                                keybuf[(step - SP_RX0)*8 +: 8] <= rx_byte;
                            if (step == SP_TX_READ)
                                dio_oe <= 1'b0;     // lepas DIO untuk dibaca
                            step <= step + 6'd1;
                            st   <= ST_DECODE;
                        end else begin
                            bitn   <= bitn + 3'd1;
                            tm_clk <= 1'b0;
                            phase  <= 1'b0;
                            cnt    <= CLK_HALF;
                            if (!rx_mode)
                                dio_o <= sh[1];
                        end
                    end
                end

                // -------------------------------------------------------
                ST_DELAY: begin
                    if (cnt != 0) cnt <= cnt - 16'd1;
                    else          st  <= ST_DECODE;
                end

                default: st <= ST_DECODE;
            endcase
        end
    end

endmodule
