// Only the clock manager is replaced. All clock counts are in fabric cycles.
module creator_dcm #(parameter CLKFX_DIVIDE=1, CLKFX_MULTIPLY=3)
(input clkin, output clk_out_200, nclk_out_200, clk_out_25);
    assign clk_out_200=clkin;
    assign nclk_out_200=~clkin;
    assign clk_out_25=0;
endmodule

module system_test;
    reg clk=0, reset=1;
    always #4 clk=~clk;
    reg [1:0] ss=3, sck=2, mosi=0;
    wire [1:0] miso,irq;
    reg [15:0] lfsr=1;
    always @(posedge clk) lfsr <= {lfsr[14:0],lfsr[15]^lfsr[13]^lfsr[12]^lfsr[10]};
    system dut(.clk_50(clk),.resetn(reset),.pdm_data(lfsr[7:0]),.mic_irq(irq),
        .rpi_mosi(mosi[0]),.rpi_ss(ss[0]),.rpi_sck(sck[0]),.rpi_miso(miso[0]),
        .esp_mosi(mosi[1]),.esp_ss(ss[1]),.esp_sck(sck[1]),.esp_miso(miso[1]),
        .PI_TX(1'b1),.ESP_TX(1'b1),.GPIO_24(1'b1),.GPIO_25(1'b1));
    // Compare the retimed filter against the original module with identical
    // CIC input and coefficient data. Both issue identical coefficient reads.
    wire old_wr;
    wire [15:0] old_pcm;
    wire [6:0] old_addr;
    reg [2:0] old_valid;
    reg [15:0] old_q, old_qq, old_qqq;
    integer verified=0;
    mic_fir_original #(.DATA_WIDTH(16),.CHANNELS(8),.CHANNELS_WIDTH(3),
        .FIR_TAP_WIDTH(16),.FIR_TAP(128),.FIR_TAP_ADDR(7)) original(
        .clk(clk),.resetn(reset),
        .data_load(dut.mic_array0.mic_array0.write_memory),
        .ce(dut.mic_array0.mic_array0.write_memory),
        .channel(dut.mic_array0.mic_array0.channel),
        .data_in(dut.mic_array0.mic_array0.boundered_data),
        .coeff_addr(old_addr),.coeff_data(dut.mic_array0.coeff_data),
        .data_out(old_pcm),.write_data_mem(old_wr));
    always @(posedge clk) begin
        old_valid <= {old_valid[1:0],old_wr};
        old_q <= old_pcm;
        old_qq <= old_q; old_qqq <= old_qq;
        if(!reset && $test$plusargs("pdm")) begin
            if(old_addr!==dut.mic_array0.coeff_addr || old_valid[2]!==dut.tap_write)
                $fatal(1,"FIR alignment");
            if(dut.tap_write) begin
                if(old_qqq!==dut.tap_data || (verified>=8*144 && ^old_qqq===1'bx))
                    $fatal(1,"FIR mismatch at write %d",verified);
                verified=verified+1;
            end
        end
    end
    integer port=1;
    task shift(input [15:0] tx,output reg [15:0] rx);
        integer j;
        begin
            for(j=15;j>=0;j=j-1) begin
                // ESPHome uses mode 3, 8 MHz. Vary the sampling phase
                // with 75/8 fabric clocks per half-bit. Pi uses mode 0.
                sck[port]=0;
                mosi[port]=tx[j^8];
                if(port) #75; else repeat(7) @(negedge clk);
                rx[j^8]=miso[port];
                sck[port]=1;
                if(port) #75;
                else begin
                    repeat(8) @(negedge clk);
                    sck[port]=0;
                end
            end
        end
    endtask
    task start(input [14:0] addr,input rd);
        reg [15:0] dummy;
        begin
            ss[port]=0;
            repeat(8) @(negedge clk);
            shift({addr,rd},dummy);
        end
    endtask
    task stop_spi;
        begin
            repeat(10) @(negedge clk);
            ss[port]=1;
            repeat(10) @(negedge clk);
        end
    endtask
    task write_word(input [14:0] addr,input [15:0] data);
        reg [15:0] dummy;
        begin start(addr,0);shift(data,dummy);stop_spi();end
    endtask
    task check_word(input [14:0] addr,input [15:0] expected);
        reg [15:0] value;
        begin
            start(addr,1);shift(0,value);stop_spi();
            if(value!==expected) $fatal(1,"port %d addr %h got %h want %h",port,addr,value,expected);
        end
    endtask
    integer i,c,f,vectors,reference;
    reg [15:0] data,got,expected[0:511],raw[0:4095],target[0:7];
    reg wr=0;
    reg [15:0] taps[0:127];
    integer total,changed;
    initial begin
        #56000000;
        $fatal(1,"system test timeout");
    end
    initial if($test$plusargs("pdm")) begin
        $readmemh("build/coeff.hex",taps);
        repeat(8) @(negedge clk);reset=0;
        repeat(12) @(negedge clk);
        start('h2000,0);
        for(i=0;i<128;i=i+1) shift(taps[i],got);
        stop_spi();
        for(i=0;i<128;i=i+1)
            if(dut.mic_array0.mic_fir_coeff0.ram[i]!==taps[i]) $fatal(1,"tap %d",i);
        @(posedge irq[1]);
        repeat(14) @(negedge clk);
        check_word('h5002,1);
        check_word('h5001,1);
        // Recover the complete raw frame through the Pi SPI port.
        port=0;
        start('h2000,1);
        for(i=0;i<4096;i=i+1) begin shift(0,got);raw[i]=got;end
        stop_spi();
        // Compare with independently averaged PCM after filter warmup.
        port=1;changed=0;
        start('h5200,1);
        for(i=0;i<512;i=i+1) begin
            shift(0,got);
            if(i>=144) begin
                total=0;
                for(c=0;c<8;c=c+1) total=total+$signed(raw[c*512+i-4]);
                if(^got===1'bx || $signed(got)!==total/8) $fatal(1,"PDM mismatch %d",i);
                if(i>144 && got!=data) changed=changed+1;
                data=got;
            end
        end
        stop_spi();
        check_word('h5002,1);
        $display("Aligned upstream FIR writes checked: %0d",verified);
        if(verified<4096) $fatal(1,"short FIR run");
        if(!changed) $fatal(1,"constant output");
        $display("PDM: 128 FIR writes, 4096 raw reads and 512 mono reads passed (368 checked after warmup)");
        $finish;
    end else begin
        // Accelerate the FIR stream while retaining the real raw buffer,
        // deinterleaver, bank counter, bus arbiter and both SPI bridges.
        force dut.mic_array0.mic_array0.write_data=wr;
        force dut.mic_array0.mic_array0.data_out_p=data;
        repeat(8) @(negedge clk); reset=0;
        repeat(12) @(negedge clk);
        check_word('h5000,'hbf01);
        check_word('h5001,0);
        check_word('h5200,0);
        check_word(0,'hbad2);
        check_word(1,'h6032);
        check_word(2,10);
        check_word(3,1);
        check_word(4,1);
        check_word(5,3);
        check_word('h0006,186);
        check_word(7,3);
        check_word(8,15);
        check_word(9,177);
        check_word(10,0);
        check_word(11,1);
        check_word(12,0);
        write_word('h2003,'h1234);
        if(dut.mic_array0.mic_fir_coeff0.ram[3]!=='h1234) $fatal(1,"FIR write");
`ifdef TEST_DUAL
        check_word('h5006,'hdb01);
        check_word('h5007,0);
        vectors=$fopen("build/dual.txt","r");
`ifdef TEST_ADAPTIVE
        check_word('h5008,'had01);
        check_word('h5009,0);
        reference=$fopen("build/adaptive_mixed.txt","r");
`else
        reference=$fopen("build/mixed.txt","r");
`endif
`else
        vectors=$fopen("build/rtl.txt","r");
        reference=$fopen("build/mono.txt","r");
`endif
        for(f=1;f<=4;f=f+1) begin
            port=f%2;
            start('h5010,0);
            for(c=0;c<8;c=c+1) begin
                if($fscanf(vectors,"%d",target[c])!=1) $fatal(1,"target");
                shift(target[c],got);
            end
            stop_spi();
`ifdef TEST_DUAL
            start('h5018,0);
            for(c=0;c<8;c=c+1) begin
                if($fscanf(vectors,"%d",target[c])!=1) $fatal(1,"reference target");
                shift(target[c],got);
            end
            stop_spi();
            write_word('h5007,(f-1) | ((f==2 || f==3) ? 4 : 0));
`endif
`ifdef TEST_ADAPTIVE
            if(f<=3) write_word('h5009,f==3 ? 2 : 1);
`endif
            write_word('h5005,f);
`ifdef TEST_DUAL
            write_word('h5007,0);
            write_word('h5019,'h6777);
`endif
            check_word('h5005,f);
            // A later staging write and duplicate commit cannot corrupt this frame.
            write_word('h5010,'h7000);
            write_word('h5005,'hffff);
            check_word('h5001,f==1 ? 12 : 13);
            for(i=0;i<512;i=i+1) begin
                for(c=0;c<8;c=c+1) begin
                    if($fscanf(vectors,"%d",data)!=1) $fatal(1,"PCM");
                    raw[c*512+i]=data;
                    wr=1; @(negedge clk); wr=0;
                    if(i==511 && c==7) begin
                        if(irq!=={2{f[0]}}) $fatal(1,"raw IRQ");
`ifdef TEST_ADAPTIVE
                        repeat(18) begin
`elsif TEST_DUAL
                        repeat(14) begin
`else
                        repeat(11) begin
`endif
                            if(dut.beam0.frame_id!==f-1) $fatal(1,"early bank");
                            @(negedge clk);
                        end
                        if(dut.beam0.frame_id!==f-1) $fatal(1,"early last sample");
                        @(negedge clk);
                    end else repeat(12) @(negedge clk);
                end
                if($fscanf(reference,"%d",expected[i])!=1) $fatal(1,"reference");
            end
            if(dut.beam0.frame_id!==f) $fatal(1,"late bank");
            port=1-port;
            // ESPHome snapshots all six BF01 words in one CS assertion.
            start('h5000,1);
            for(i=0;i<6;i=i+1) begin
                shift(0,got);
                if(got !== (i==0 ? 16'hbf01 : (i==1 ? 16'd9 : f[15:0])))
                    $fatal(1,"snapshot port %d word %d got %h",port,i,got);
            end
            stop_spi();
            check_word('h5001,9);
            check_word('h5002,f);
            check_word('h5003,f);
`ifdef TEST_ADAPTIVE
            for(c=0;c<3;c=c+1) begin
                if($fscanf(reference,"%d",target[c])!=1) $fatal(1,"coefficient");
                check_word('h500a+c,target[c]);
            end
            check_word('h500d,f==4 ? 0 : (f==3 ? 2 : 1));
            check_word('h5009,f==4 ? 0 : (f==3 ? 2 : 1));
`endif
`ifdef TEST_DUAL
            check_word('h5007,(f-1) | ((f==2 || f==3) ? 4 : 0));
`endif
            check_word('h5004,f);
            start('h5200,1);
            for(i=0;i<512;i=i+1) begin
                shift(0,got);
                if(got!==expected[i]) $fatal(1,"frame %d mono[%d]=%h expected %h",f,i,got,expected[i]);
            end
            stop_spi();
            for(c=0;c<8;c=c+1) begin
                check_word('h2000+c*512,raw[c*512]);
                check_word('h2000+c*512+511,raw[c*512+511]);
            end
            check_word('h5002,f);
            $display("Frame %0d: raw IRQ, commit, all 512 mono words and raw endpoints passed",f);
        end
        reset=1;repeat(4) @(negedge clk);reset=0;
        repeat(12) @(negedge clk);
        check_word('h5001,0);check_word('h5002,0);check_word('h5200,0);
        $finish;
    end
endmodule
