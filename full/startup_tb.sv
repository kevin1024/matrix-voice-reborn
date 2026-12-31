// Simulate bad RAM initialization independent of the Verilog initial block.
module startup_test;
    reg clk=0, rst=0, request=0, we=0;
    reg [14:0] addr=0;
    reg [15:0] data=0;
    wire [15:0] out,rate,gain,vol,length;
    wire ack,mute,hp,flush;
    always #1 clk=~clk;
    wb_bram #(.DATA_WIDTH(16),.ADDR_WIDTH(15),.VERSION(64'hbad26032000a0001),
        .CLKFX_DIVIDE(1),.CLKFX_MULTIPLY(3),.DECIMATION_RATIO(186),
        .DATA_GAIN_DEFAULT(3),.VOLUMEN_INIT(15),.BIT_FRAME_N(177)) dut(
        .clk(clk),.resetn(rst),.wb_cyc_i(request),.wb_stb_i(request),.wb_we_i(we),
        .wb_adr_i(addr),.wb_dat_i(data),.wb_sel_i(2'b11),.wb_ack_o(ack),.wb_dat_o(out),
        .mic_sample_rate(rate),.mic_data_gain(gain),.dac_volumen_control(vol),
        .dac_bit_frame_number(length),.dac_mute(mute),.dac_hp_nspk(hp),.dac_fifo_flush(flush));
    integer i,j;
    reg [15:0] expected[0:12];
    initial begin
        expected[0]='hbad2; expected[1]='h6032; expected[2]=10; expected[3]=1;
        expected[4]=1; expected[5]=3; expected[6]=186; expected[7]=3;
        expected[8]=15; expected[9]=177; expected[10]=0; expected[11]=1; expected[12]=0;
        #0;
        for(j=0;j<4;j=j+1) begin
            if(j!=0) begin
                rst=1; repeat(3) @(negedge clk); rst=0;
            end
            for(i=0;i<13;i=i+1) dut.ram[i]=(j==0 ? 0 : j==1 ? 'hffff : j==2 ? 16'hxxxx : $random);
            request=1; addr=0;
            repeat(1023+13) begin
                @(negedge clk);
                if(ack!==0) $fatal(1,"early ack");
            end
            for(i=0;i<13;i=i+1) begin
                addr=i; request=1;
                @(negedge clk);
                if(ack!==1 || out!==expected[i]) $fatal(1,"boot %d reg %d read %h",j,i,out);
                request=0; @(negedge clk);
            end
            if(rate!==186 || gain!==3 || vol!==15 || length!==177 ||
               mute!==0 || hp!==1 || flush!==0) $fatal(1,"boot %d outputs %h %h %h %h %b %b %b",j,rate,gain,vol,length,mute,hp,flush);
            repeat(16) @(negedge clk);
            addr=0;data=0;request=1;we=1;
            @(negedge clk);request=0;we=0;
            @(negedge clk);request=1;
            @(negedge clk);
            if(ack!==1 || out!==expected[0]) $fatal(1,"identity not protected");
            request=0; @(negedge clk);
            addr=7;data=6;request=1;we=1;
            @(negedge clk); we=0;request=0;
            repeat(18) @(negedge clk);
            if(gain!==6) $fatal(1,"runtime update failed");
        end
        $display("Zero, ones, unknown and random RAM boot tests passed, including reset-free startup");
        $finish;
    end
endmodule
