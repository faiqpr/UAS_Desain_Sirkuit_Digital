// =============================================================================
// tm1638_model.v
// Model perilaku (behavioral) chip TM1638 + modul LED&KEY untuk simulasi.
//   * Menerima perintah/data LSB-first di tepi naik CLK selama STB = 0.
//   * Perintah 0x40/0x44 : mode tulis (auto-increment / alamat tetap)
//     Perintah 0x42      : mode baca tombol (4 byte dikirim ke master)
//     Perintah 0xC0..CF  : set alamat display
//     Perintah 0x80..8F  : kontrol display
//   * DIO open-drain: model hanya menarik DIO ke 0 (pull-up di testbench).
// =============================================================================
`timescale 1ns / 1ps

module tm1638_model (
    input        stb,
    input        clk,
    inout        dio,
    input  [7:0] keys          // S1..S8 (1 = ditekan)
);

    reg [7:0] mem [0:15];      // RAM display: genap = digit, ganjil = LED
    reg [3:0] disp_ctrl;
    reg [3:0] addr;
    reg       auto_inc;
    reg       read_mode;
    reg [7:0] shreg;
    reg [7:0] kb;
    integer   bitcnt, bytecnt;
    integer   rbit, rbyte;
    reg       pull_low;
    integer   frames;          // jumlah perintah kontrol display yang diterima
    integer   i;

    assign dio = pull_low ? 1'b0 : 1'bz;

    // byte scan tombol ke-n: bit0 = S(n+1), bit4 = S(n+5)
    function [7:0] key_byte;
        input integer n;
        begin
            key_byte = {3'b000, keys[n+4], 3'b000, keys[n]};
        end
    endfunction

    initial begin
        for (i = 0; i < 16; i = i + 1) mem[i] = 8'h00;
        disp_ctrl = 4'h0;
        addr      = 4'h0;
        auto_inc  = 1'b1;
        read_mode = 1'b0;
        pull_low  = 1'b0;
        bitcnt    = 0;
        bytecnt   = 0;
        frames    = 0;
    end

    always @(negedge stb) begin
        bitcnt    = 0;
        bytecnt   = 0;
        read_mode = 1'b0;
        rbit      = 0;
        rbyte     = 0;
    end

    always @(posedge stb) begin
        pull_low  = 1'b0;
        read_mode = 1'b0;
    end

    // terima byte dari master
    always @(posedge clk) begin
        if (!stb && !read_mode) begin
            shreg  = {dio, shreg[7:1]};
            bitcnt = bitcnt + 1;
            if (bitcnt == 8) begin
                bitcnt = 0;
                if (bytecnt == 0) begin
                    casez (shreg)
                        8'b01??_????: begin
                            auto_inc  = ~shreg[2];
                            read_mode = (shreg[1:0] == 2'b10);
                        end
                        8'b11??_????: addr = shreg[3:0];
                        8'b10??_????: begin
                            disp_ctrl = shreg[3:0];
                            frames    = frames + 1;
                        end
                        default: ;
                    endcase
                end else begin
                    mem[addr] = shreg;
                    if (auto_inc) addr = addr + 4'd1;
                end
                bytecnt = bytecnt + 1;
            end
        end
    end

    // kirim data tombol ke master (bit keluar setelah tepi turun CLK)
    always @(negedge clk) begin
        if (!stb && read_mode) begin
            kb       = key_byte(rbyte);
            pull_low = ~kb[rbit];
            rbit = rbit + 1;
            if (rbit == 8) begin
                rbit  = 0;
                rbyte = (rbyte + 1) % 4;
            end
        end
    end

endmodule
