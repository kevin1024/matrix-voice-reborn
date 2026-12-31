module mix_test;
    reg clk=0, reset=1, valid=0;
    reg signed [15:0] speech, tv;
    reg [1:0] k;
    reg [8:0] idx;
    wire [8:0] out_idx;
    wire out_valid;
    wire signed [15:0] result;
    beam_mix dut(.*);
    always #1 clk=~clk;
    integer x,y,g,n;
    integer corners[0:6];
    task check(input integer a,b,gain);
        integer want;
        begin
            n=n+1;
            speech=a; tv=b; k=gain; idx=n; valid=1;
            @(negedge clk); valid=0;
            repeat(2) @(negedge clk);
            want=(4*a-b*gain) >>> 2;
            if(want>32767) want=32767;
            if(want< -32768) want=-32768;
            if(out_valid!==1 || out_idx!==idx || result!==want[15:0])
                $fatal(1,"mix %d %d %d got %d expected %d",a,b,gain,result,want);
        end
    endtask
    initial begin
        corners[0]=-32768; corners[1]=-32767; corners[2]=-1;
        corners[3]=0; corners[4]=1; corners[5]=32766; corners[6]=32767;
        n=0;
        repeat(3) @(negedge clk);
        reset=0;
        for(g=0;g<4;g=g+1)
            for(x=0;x<7;x=x+1)
                for(y=0;y<7;y=y+1)
                    check(corners[x],corners[y],g);
        valid=1; @(negedge clk); reset=1; valid=0;
        @(negedge clk); reset=0;
        repeat(3) begin
            @(negedge clk);
            if(out_valid!==0) $fatal(1,"reset leak");
        end
        $display("%d signed mixer cases and reset passed",n);
        $finish;
    end
endmodule
