// Exercise events whose alignment cannot easily be controlled over SPI.
module boundary_test;
    reg clk=0, reset=0, tap_write=0, stb=0, cyc=0, we=0;
    always #1 clk=~clk;
    reg [15:0] tap_data=0,wdata=0;
    reg [11:0] tap_addr=0,addr=0;
    wire [15:0] rdata;
    wire ack;
    wb_beam dut(.*);
    task bus(input wr,input [11:0] a,input [15:0] d);
        begin
            addr=a; wdata=d; we=wr; cyc=1; stb=1;
            @(negedge clk);
            if(ack!==1 || (!wr && rdata!==d)) $fatal(1,"addr %h got %h want %h",a,rdata,d);
            stb=0;cyc=0;we=0;
            @(negedge clk);
            if(ack!==0) $fatal(1,"ack stuck");
        end
    endtask
    initial begin
        repeat(4) @(negedge clk);
        bus(0,1,0); // no external reset pulse
        bus(1,'h10,'h1234);
`ifdef DUAL_BEAM
        bus(0,6,'hdb01);
        bus(1,7,1);
        bus(1,'h18,'h1112);
`endif
`ifdef ADAPTIVE_BEAM
        bus(1,9,1);
`endif
        bus(1,5,'h1111);
`ifdef ADAPTIVE_BEAM
        bus(1,9,2);
`endif
`ifdef DUAL_BEAM
        bus(1,7,6);
        bus(1,'h18,'h3334);
`endif
        bus(1,'h10,'h5678);
        tap_write=1; @(negedge clk); tap_write=0;
        // Commit B exactly as the core samples A.
        bus(1,5,'h2222);
        bus(0,1,4);
        bus(0,4,'h1111);
        bus(0,5,'h2222);
        if(dut.core.frame_targets[15:0]!=='h1234) $fatal(1,"commit race");
`ifdef DUAL_BEAM
        bus(0,7,1);
        if(dut.tv_core.frame_targets[15:0]!=='h1112 ||
           dut.tv_committed[15:0]!=='h3334 || dut.committed[15:0]!=='h1234 ||
           dut.queued!==6) $fatal(1,"hold or reference race");
`endif
`ifdef ADAPTIVE_BEAM
        bus(0,9,1);
        if(dut.adapt_queued!==2 || dut.adapt_shadow!==0) $fatal(1,"mode race");
`endif
        // Force an overrun. Control continues working, audio fails closed.
        tap_write=1;tap_addr=1;repeat(3) @(negedge clk);tap_write=0;
        bus(0,1,6);bus(0,'h200,0);
        reset=1; @(negedge clk); reset=0;
        bus(0,1,0);bus(0,4,0);bus(0,5,0);
`ifdef DUAL_BEAM
        bus(0,7,0);
`ifdef ADAPTIVE_BEAM
        bus(0,9,0);bus(0,10,0);bus(0,11,0);bus(0,12,0);bus(0,13,0);
        bus(1,9,1);bus(1,5,1);
        force dut.first=1;
        @(negedge clk);
        release dut.first;
        bus(0,9,1);
        // A missing next command must drop out of learning.
        force dut.first=1;
        @(negedge clk);
        release dut.first;
        bus(0,9,0);
`endif
        force dut.tv_valid=1;
        @(negedge clk);
        release dut.tv_valid;
        bus(0,1,2);
        bus(0,'h200,0);
`endif
        $display("Startup, concurrent commit, sticky fault and reset passed");
        $finish;
    end
endmodule
