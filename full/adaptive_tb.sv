module adaptive_test;
    reg clk=0,reset=1,valid=0;
    reg [8:0] idx;
    reg signed [15:0] speech,tv;
    reg [1:0] k,mode;
    wire out_valid;
    wire [8:0] out_idx;
    wire signed [15:0] result;
    wire signed [9:0] w0,w1,w2;
    wire [1:0] operation;
    adaptive_mix dut(.*);
    always #1 clk=~clk;
    integer f,n,j,want,r0,r1,r2,clear;
    initial begin
        f=$fopen("build/adapt.txt","r");
        repeat(3) @(negedge clk);
        for(n=0;n<8192;n=n+1) begin
            if($fscanf(f,"%d%d%d%d%d%d%d%d%d",speech,tv,k,mode,clear,want,r0,r1,r2)!=9)
                $fatal(1,"bad vector");
            if(clear) begin
                reset=1;
                @(negedge clk);
            end
            reset=0; valid=1; idx=n;
            @(negedge clk); valid=0;
            speech='x; tv='x; mode='x; k='x;
            for(j=0;j<6;j=j+1) begin
                if(out_valid!==0) $fatal(1,"early output");
                @(negedge clk);
            end
            if(out_valid!==1 || out_idx!==idx || result!==want[15:0] ||
               dut.w0!==r0[9:0] || dut.w1!==r1[9:0] || dut.w2!==r2[9:0])
                $fatal(1,"sample %d got %d expected %d weights %d %d %d want %d %d %d",
                       n,result,want,dut.w0,dut.w1,dut.w2,r0,r1,r2);
            @(negedge clk);
        end
        $display("8192 adaptive outputs, indices and coefficient triples matched");
        $finish;
    end
endmodule
