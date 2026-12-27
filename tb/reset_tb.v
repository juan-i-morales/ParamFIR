`timescale 1ns / 1ps
// Reset with data in flight: fir_sym, halfband_x2 (HB1) and chain_x16.
// After any reset the outputs must be bit-identical to those of the first run
// after power-up. Coefficient files are written by scripts/sim_reset.py.
module reset_tb;
    localparam integer L      = 2048;   // compared clocks (> latency + group delay of the chain)
    localparam integer Dirty  = 1500;   // minimum clocks of other data before each reset
    localparam integer Phases = 16;     // reset position inside the slowest ce period

    reg clk = 0, rst = 1;
    reg signed [15:0] data_in = 0;
    reg [3:0] cnt = 0;
    wire signed [15:0] y_fir, y_hb, y_ch;
    wire sample_ce;

    // ce pattern of the stand-alone modules, restarted by rst
    wire ce16 = (cnt == 0);
    wire ce8  = (cnt[2:0] == 0);

    always #4.069 clk = ~clk;                  // 122.88 MHz
    always @(posedge clk) cnt <= rst ? 4'd0 : cnt + 1'b1;

    fir_sym #(.NCoeff(41), .Coeff_File("coeff_ch.dat")) u_fir (
        .clk(clk), .rst(rst), .ce(ce16), .data_in(data_in), .data_out(y_fir));

    halfband_x2 #(.NCoeff(19), .Coeff_File("coeff_hb1.dat")) u_hb (
        .clk(clk), .rst(rst), .ce_in(ce16), .ce_out(ce8), .data_in(data_in), .data_out(y_hb));

    chain_x16 u_chain (
        .clk(clk), .rst(rst), .data_in(data_in), .sample_ce(sample_ce), .data_out(y_ch));

    reg signed [15:0] stim [0:L-1];
    reg [47:0] ref_y [0:L-1];           // {fir_sym, halfband_x2, chain_x16}
    wire [47:0] y = {y_fir, y_hb, y_ch};

    integer n, ph, w, i, trials, err_rst, err_run;
    integer act_fir, act_hb, act_ch;    // non-zero reference clocks per DUT
    integer bad_fir, bad_hb, bad_ch;

    // Hold rst for 'width' clock edges with random data on the input
    task apply_reset(input integer width);
        integer k;
        begin
            rst = 1;
            for (k = 0; k < width; k = k + 1) begin
                data_in = $random;
                @(posedge clk); #1;
                if (y !== 48'd0) err_rst = err_rst + 1;
                @(negedge clk);
            end
            rst = 0;
        end
    endtask

    initial begin
        for (i = 0; i < L; i = i + 1) stim[i] = $random;
        trials = 0; err_rst = 0; err_run = 0;
        act_fir = 0; act_hb = 0; act_ch = 0;
        bad_fir = 0; bad_hb = 0; bad_ch = 0;

        // Reference run after power-up
        @(negedge clk);
        apply_reset(4);
        for (n = 0; n < L; n = n + 1) begin
            data_in = stim[n];
            @(posedge clk); #1;
            ref_y[n] = y;
            if (y_fir !== 0) act_fir = act_fir + 1;
            if (y_hb  !== 0) act_hb  = act_hb  + 1;
            if (y_ch  !== 0) act_ch  = act_ch  + 1;
            @(negedge clk);
        end

        for (w = 1; w <= 5; w = w + 4)              // reset widths: 1 and 5 clocks
            for (ph = 0; ph < Phases; ph = ph + 1) begin
                apply_reset(4);                     // known phase
                for (n = 0; n < Dirty + ph; n = n + 1) begin
                    data_in = $random;              // fill the pipelines
                    @(posedge clk); #1;
                    @(negedge clk);
                end
                apply_reset(w);                     // reset under test
                for (n = 0; n < L; n = n + 1) begin
                    data_in = stim[n];
                    @(posedge clk); #1;
                    if (y !== ref_y[n]) begin
                        err_run = err_run + 1;
                        if (y[47:32] !== ref_y[n][47:32]) bad_fir = bad_fir + 1;
                        if (y[31:16] !== ref_y[n][31:16]) bad_hb  = bad_hb + 1;
                        if (y[15:0]  !== ref_y[n][15:0])  bad_ch  = bad_ch + 1;
                    end
                    @(negedge clk);
                end
                trials = trials + 1;
            end

        $display("trials=%0d nonzero_in_reset=%0d", trials, err_rst);
        $display("active reference clocks: fir_sym=%0d halfband_x2=%0d chain_x16=%0d",
                 act_fir, act_hb, act_ch);
        $display("mismatches: fir_sym=%0d halfband_x2=%0d chain_x16=%0d", bad_fir, bad_hb, bad_ch);
        if (err_rst == 0 && err_run == 0 &&
            act_fir > L/4 && act_hb > L/4 && act_ch > L/4) $display("RESET: PASS");
        else                                            $display("RESET: FAIL");
        $finish;
    end
endmodule
