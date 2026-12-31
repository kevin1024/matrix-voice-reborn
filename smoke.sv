// Exercise actual upstream PDM -> CIC -> FIR with a passive beamformer tap.
module smoke;
    reg clk=0, reset=1;
    always #1 clk=~clk;
    reg [15:0] lfsr=1;
    always @(posedge clk) lfsr <= {lfsr[14:0],lfsr[15]^lfsr[13]^lfsr[12]^lfsr[10]};
    wb_mic_array #(.SYS_FREQ_HZ(150000000), .ADDR_WIDTH(15), .DATA_WIDTH(16),
        .PDM_FREQ_HZ(3000000), .PDM_RATIO(49), .PDM_READING_TIME(28)) mic(
        .clk(clk), .resetn(reset), .pdm_data(lfsr[7:0]), .wb_clk(clk),
        .wb_stb_i(1'b0), .wb_cyc_i(1'b0), .wb_we_i(1'b0), .wb_sel_i(2'b0),
        .wb_adr_i(15'b0), .wb_dat_i(16'b0), .sample_rate(16'd186), .data_gain(16'd3));
    wire wr=mic.mic_array0.write_data;
    wire [15:0] pcm=mic.mic_array0.data_out_p;
    wire [2:0] ch=mic.mic_array0.wr_addr[2:0];
    wire fault, valid;
    wire signed [15:0] mono;
    beamformer tap(.clk(clk),.reset(reset),.valid(wr),.channel(ch),.pcm(pcm),
        .targets(128'b0),.fault(fault),.mono_valid(valid),.mono(mono));
    integer cycles=0, last=0, gap=100000, count=0, changed=0, prev=0, period=0;
    integer history[0:3];
    integer raw_sum=0, irq_cycle=0;
    wire signed [15:0] signed_pcm=pcm;
    integer tap_expected;
    initial begin
        $readmemh("build/coeff.hex",mic.mic_fir_coeff0.ram);
        repeat(4) @(negedge clk);
        reset=0;
    end
    always @(posedge clk) begin
        cycles=cycles+1;
        if (cycles>5100000 || fault) $fatal(1,"timeout or tap fault");
        if(wr) begin
            if(last && cycles-last<gap) gap=cycles-last;
            last=cycles;
            raw_sum=raw_sum+signed_pcm;
            if(ch==7) begin
                // Compare before overwriting the four-sample delay line.
                tap_expected=history[count%4];
                history[count%4]=raw_sum/8;
                raw_sum=0;
            end
        end
        if(mic.irq && !irq_cycle) irq_cycle=cycles;
        if(valid) begin
            count=count+1;
            if(count>136) begin
                if(^mono === 1'bx) $fatal(1,"unknown PCM after FIR warmup");
                if($signed(mono)!==tap_expected) $fatal(1,"raw sum mismatch");
                if(mono!=prev) changed=changed+1;
                prev=mono;
            end
            if(count==511) period=cycles;
            if(count==512) begin
                if(!changed || cycles-period!=9350) $fatal(1,"constant or unexpected cadence");
                $display("Upstream: %0d mono samples, minimum write gap %0d clocks, period %0d clocks",count,gap,cycles-period);
                if(!irq_cycle || cycles-irq_cycle!=10) $fatal(1,"IRQ alignment");
                $display("Last mono valid observed %0d clocks after raw bank toggle",cycles-irq_cycle);
                $finish;
            end
        end
    end
endmodule
