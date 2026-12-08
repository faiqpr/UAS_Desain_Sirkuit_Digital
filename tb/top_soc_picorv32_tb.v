// =============================================================================
// top_soc_picorv32_tb.v
// Testbench SoC PicoRV32 (iverilog). Menjalankan firmware_sim.hex
// (firmware demo dengan tick 1 ms supaya simulasi cepat) lalu memeriksa:
//   1. CPU boot dan menulis display TM1638 (counter tampil di 7-segment)
//   2. Counter bertambah seiring waktu
//   3. Pin GPIO PMOD = 8 bit bawah counter
//   4. Tombol S1 (reset counter) dan LED mengikuti tombol yang ditekan
//   5. Tombol S2 (pause) -> counter berhenti, titik (DP) digit kanan menyala
//   6. CPU tidak pernah trap
// Hasil gelombang: sim/top_soc_picorv32_tb.vcd (buka dengan GTKWave)
// =============================================================================
`timescale 1ns / 1ps

// firmware untuk simulasi (path relatif terhadap folder sim/ tempat vvp dijalankan)
`ifndef SIM_FIRMWARE
`define SIM_FIRMWARE "../fw/firmware_sim.hex"
`endif

module top_soc_picorv32_tb;

    // clock 12 MHz
    reg clk = 1'b0;
    always #41.667 clk = ~clk;

    reg        rst_n = 1'b0;
    reg  [2:0] sw    = 3'b101;
    reg  [7:0] keys  = 8'h00;

    wire [7:0] gpio;
    wire       led_r, led_g, led_b;
    wire       tm_cs, tm_clk, tm_dio;

    pullup (tm_dio);            // pull-up DIO (di board: resistor pull-up)

    top_soc_picorv32 #(
        .TM_CLK_HALF (12),
        .TM_FRAME_GAP(2000)     // refresh lebih sering supaya simulasi cepat
    ) dut (
        .clk   (clk),
        .rst_n (rst_n),
        .gpio  (gpio),
        .led_r (led_r),
        .led_g (led_g),
        .led_b (led_b),
        .sw    (sw),
        .tm_cs (tm_cs),
        .tm_clk(tm_clk),
        .tm_dio(tm_dio)
    );

    defparam dut.u_rom.INIT_FILE = `SIM_FIRMWARE;

    tm1638_model u_tm1638 (
        .stb (tm_cs),
        .clk (tm_clk),
        .dio (tm_dio),
        .keys(keys)
    );

    // -------------------------------------------------------------------------
    // Fungsi bantu: ubah isi display model menjadi angka heksadesimal
    // -------------------------------------------------------------------------
    function [4:0] seg2hex;     // {valid, nibble}
        input [6:0] seg;
        begin
            case (seg)
                7'h3F: seg2hex = 5'h10; 7'h06: seg2hex = 5'h11;
                7'h5B: seg2hex = 5'h12; 7'h4F: seg2hex = 5'h13;
                7'h66: seg2hex = 5'h14; 7'h6D: seg2hex = 5'h15;
                7'h7D: seg2hex = 5'h16; 7'h07: seg2hex = 5'h17;
                7'h7F: seg2hex = 5'h18; 7'h6F: seg2hex = 5'h19;
                7'h77: seg2hex = 5'h1A; 7'h7C: seg2hex = 5'h1B;
                7'h39: seg2hex = 5'h1C; 7'h5E: seg2hex = 5'h1D;
                7'h79: seg2hex = 5'h1E; 7'h71: seg2hex = 5'h1F;
                default: seg2hex = 5'h00;
            endcase
        end
    endfunction

    reg  [31:0] disp_val;
    reg         disp_ok;
    reg  [7:0]  disp_leds;
    reg  [7:0]  disp_dp;
    integer     d;
    reg  [4:0]  h;

    task read_display;
        begin
            disp_val = 0;
            disp_ok  = 1'b1;
            for (d = 0; d < 8; d = d + 1) begin
                h = seg2hex(u_tm1638.mem[2*d][6:0]);
                if (!h[4]) disp_ok = 1'b0;
                disp_val     = {disp_val[27:0], h[3:0]};
                disp_leds[d] = u_tm1638.mem[2*d+1][0];
                disp_dp[7-d] = u_tm1638.mem[2*d][7];
            end
        end
    endtask

    task wait_frames;
        input integer n;
        integer target;
        begin
            target = u_tm1638.frames + n;
            wait (u_tm1638.frames >= target);
        end
    endtask

    task wait_ms;
        input integer ms;
        integer k;
        begin
            for (k = 0; k < ms; k = k + 1) #1000000;
        end
    endtask

    integer errors = 0;
    task check;
        input        cond;
        input [8*64-1:0] msg;
        begin
            if (cond) $display("[%t] PASS : %0s", $time, msg);
            else begin
                $display("[%t] FAIL : %0s", $time, msg);
                errors = errors + 1;
            end
        end
    endtask

    task print_state;
        begin
            read_display;
            $display("[%t]   7seg=%08h  dp=%b  led=%b  gpio=%02h  rgb(n)=%b%b%b  ctrl=%h",
                     $time, disp_val, disp_dp, disp_leds, gpio, led_b, led_g, led_r,
                     u_tm1638.disp_ctrl);
        end
    endtask

    // CPU trap -> error
    always @(posedge clk) begin
        if (dut.cpu_trap) begin
            $display("[%t] FAIL : CPU trap!", $time);
            errors = errors + 1;
            $finish;
        end
    end

    // -------------------------------------------------------------------------
    // Skenario uji
    // -------------------------------------------------------------------------
    reg [31:0] v1, v2;

    initial begin
        $timeformat(-3, 3, " ms", 10);
        $dumpfile("top_soc_picorv32_tb.vcd");
        $dumpvars(0, top_soc_picorv32_tb);

        $display("==== Simulasi SoC PicoRV32 + AXI4-Lite + GPIO + TM1638 ====");
        #1000;
        rst_n = 1'b1;

        // 1. boot: tunggu beberapa frame refresh TM1638
        wait_ms(2);
        wait_frames(2);
        print_state;
        check(disp_ok, "display menampilkan angka heksadesimal valid");
        check(u_tm1638.disp_ctrl == 4'hF, "display ON, kecerahan 7 (perintah 0x8F)");
        v1 = disp_val;

        // 2. counter bertambah
        wait_ms(5);
        wait_frames(2);
        print_state;
        v2 = disp_val;
        check(v2 > v1, "counter bertambah seiring waktu");
        check(gpio == disp_val[7:0], "GPIO PMOD = 8 bit bawah counter");

        // 3. tekan S1 -> counter reset, LED1 menyala
        keys = 8'b0000_0001;
        wait_ms(1);
        wait_frames(2);
        print_state;
        check(disp_leds == 8'b0000_0001, "LED1 menyala saat S1 ditekan");
        check(disp_val <= 32'd2, "S1 mereset counter");
        keys = 8'h00;
        wait_ms(1);

        // 4. tombol lain: S6 dan S8 bersamaan
        keys = 8'b1010_0000;
        wait_ms(1);
        wait_frames(2);
        print_state;
        check(disp_leds == 8'b1010_0000, "LED6 dan LED8 mengikuti tombol S6 & S8");
        keys = 8'h00;
        wait_ms(1);

        // 5. tekan S2 -> pause
        keys = 8'b0000_0010;
        wait_ms(1);
        keys = 8'h00;
        wait_ms(1);
        wait_frames(2);
        print_state;
        v1 = disp_val;
        check(disp_dp[0] == 1'b1, "titik digit kanan menyala saat pause");
        wait_ms(4);
        wait_frames(2);
        print_state;
        check(disp_val == v1, "counter berhenti saat pause");

        // 6. tekan S2 lagi -> lanjut
        keys = 8'b0000_0010;
        wait_ms(1);
        keys = 8'h00;
        wait_ms(4);
        wait_frames(2);
        print_state;
        check(disp_val > v1, "counter berjalan lagi setelah S2 ditekan lagi");

        // 7. baca input saklar lewat GPIO_IN (dibaca langsung dari register)
        check(dut.u_gpio.in_sync[13:11] == sw, "GPIO_IN membaca saklar sw[2:0]");

        $display("============================================================");
        if (errors == 0) $display("SEMUA TES LULUS");
        else             $display("ADA %0d TES GAGAL", errors);
        $display("============================================================");
        $finish;
    end

    // batas waktu simulasi
    initial begin
        #200_000_000;
        $display("FAIL : timeout simulasi");
        $finish;
    end

endmodule
