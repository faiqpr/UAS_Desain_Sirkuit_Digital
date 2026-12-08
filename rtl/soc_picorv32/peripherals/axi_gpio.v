`timescale 1ns / 1ps
// =============================================================================
// axi_gpio.v
// GPIO 16-bit dengan antarmuka AXI4-Lite slave.
//
// Peta register (offset dari base GPIO 0x0002_0000):
//   0x00  GPIO_OUT  (RW) nilai output
//   0x04  GPIO_DIR  (RW) arah pin, 1 = output, 0 = input
//   0x08  GPIO_IN   (RO) nilai pin (sudah disinkronkan 2 flip-flop)
//
// Buffer tri-state dibuat di top level:
//   pin[i] = gpio_oe[i] ? gpio_o[i] : 1'bz ,  gpio_i[i] = pin[i]
// =============================================================================
module axi_gpio #(
    parameter integer ADDR_WIDTH = 32,
    parameter integer DATA_WIDTH = 32,
    parameter integer N_GPIO     = 16,
    parameter [15:0]  DIR_RESET  = 16'h0000          // semua input saat reset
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

    // ke pin
    output [N_GPIO-1:0]         gpio_o,
    output [N_GPIO-1:0]         gpio_oe,
    input  [N_GPIO-1:0]         gpio_i
);

    localparam [7:0] REG_OUT = 8'h00,
                     REG_DIR = 8'h04,
                     REG_IN  = 8'h08;

    reg [N_GPIO-1:0] out_reg;
    reg [N_GPIO-1:0] dir_reg;
    reg [N_GPIO-1:0] in_meta, in_sync;

    assign gpio_o  = out_reg;
    assign gpio_oe = dir_reg;

    // sinkronisasi input (hindari metastabilitas)
    always @(posedge clk) begin
        in_meta <= gpio_i;
        in_sync <= in_meta;
    end

    // fungsi bantu: terapkan WSTRB ke register
    function [N_GPIO-1:0] apply_strb;
        input [N_GPIO-1:0]       old;
        input [DATA_WIDTH-1:0]   data;
        input [DATA_WIDTH/8-1:0] strb;
        integer b;
        begin
            apply_strb = old;
            for (b = 0; b < N_GPIO; b = b + 1)
                if (strb[b/8]) apply_strb[b] = data[b];
        end
    endfunction

    // ---------------- write channel ----------------
    wire wr_go = s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid;
    assign s_axi_awready = wr_go;
    assign s_axi_wready  = wr_go;

    always @(posedge clk) begin
        if (!rst_n) begin
            out_reg      <= {N_GPIO{1'b0}};
            dir_reg      <= DIR_RESET[N_GPIO-1:0];
            s_axi_bvalid <= 1'b0;
            s_axi_bresp  <= 2'b00;
        end else begin
            if (wr_go) begin
                s_axi_bvalid <= 1'b1;
                s_axi_bresp  <= 2'b00;
                case (s_axi_awaddr[7:0])
                    REG_OUT: out_reg <= apply_strb(out_reg, s_axi_wdata, s_axi_wstrb);
                    REG_DIR: dir_reg <= apply_strb(dir_reg, s_axi_wdata, s_axi_wstrb);
                    default: s_axi_bresp <= 2'b10;          // SLVERR
                endcase
            end else if (s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end
        end
    end

    // ---------------- read channel ----------------
    wire ar_hs = s_axi_arvalid && s_axi_arready;
    assign s_axi_arready = !s_axi_rvalid;

    always @(posedge clk) begin
        if (!rst_n) begin
            s_axi_rvalid <= 1'b0;
            s_axi_rdata  <= {DATA_WIDTH{1'b0}};
            s_axi_rresp  <= 2'b00;
        end else if (ar_hs) begin
            s_axi_rvalid <= 1'b1;
            s_axi_rresp  <= 2'b00;
            case (s_axi_araddr[7:0])
                REG_OUT: s_axi_rdata <= {{(DATA_WIDTH-N_GPIO){1'b0}}, out_reg};
                REG_DIR: s_axi_rdata <= {{(DATA_WIDTH-N_GPIO){1'b0}}, dir_reg};
                REG_IN:  s_axi_rdata <= {{(DATA_WIDTH-N_GPIO){1'b0}}, in_sync};
                default: begin
                    s_axi_rdata <= {DATA_WIDTH{1'b0}};
                    s_axi_rresp <= 2'b10;
                end
            endcase
        end else if (s_axi_rready) begin
            s_axi_rvalid <= 1'b0;
        end
    end

endmodule
