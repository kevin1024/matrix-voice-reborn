module tb;
    reg clk=0,reset=1,valid=0;
    always #1 clk=~clk;
    reg [127:0] targets;
    reg signed [15:0] pcm;
    reg [2:0] channel;
    wire ready, fault, mono_valid;
    wire signed [15:0] mono;
    wire [8:0] mono_index;
    beamformer dut(.*);
    integer f,out,x,c,i,frames=0;
    initial begin
        f=$fopen("build/rtl.txt","r");
        out=$fopen("build/mono.txt","w");
        repeat(3) @(negedge clk);
        reset=0;
        while($fscanf(f,"%d",x)==1) begin
            targets[15:0]=x;
            for(c=1;c<8;c=c+1) begin
                if($fscanf(f,"%d",x)!=1) $fatal(1,"target");
                targets[c*16+:16]=x;
            end
            for(i=0;i<512;i=i+1) for(c=0;c<8;c=c+1) begin
                if($fscanf(f,"%d",pcm)!=1) $fatal(1,"input");
                // Exercise both back-to-back and irregularly spaced FIR writes.
                if(frames%2) repeat((i+3*c)%11) begin
                    @(negedge clk);
                    if(ready!==1 || mono_valid!==0) $fatal(1,"idle");
                end
                channel=c;
                valid=1;
                @(negedge clk);
                targets='x; // check atomic capture
                valid=0;
                repeat(10) begin
                    if(ready!==0 || mono_valid!==0 || fault!==0) $fatal(1,"busy");
                    @(negedge clk);
                end
                if(ready!==1 || fault!==0 || mono_valid!==(c==7)) $fatal(1,"protocol");
                if(c==7) begin
                    if(mono_index!==i || ^mono===1'bx) $fatal(1,"index or X");
                    $fdisplay(out,"%0d",mono);
                end
            end
            frames=frames+1;
        end
        if(!frames) $fatal(1,"empty");
        channel=1; valid=1;
        @(negedge clk);
        if(fault!==1 || ready!==0) $fatal(1,"channel fault");
        reset=1;
        @(negedge clk);
        reset=0; channel=0;
        repeat(2) @(negedge clk);
        if(fault!==1) $fatal(1,"overrun");
        // Abort the final channel just before publication, then check that
        // previously populated delay RAM cannot leak into the new frame.
        reset=1; valid=0;
        @(negedge clk);
        reset=0; targets=0;
        for(c=0;c<8;c=c+1) begin
            channel=c; valid=1; pcm=32767;
            @(negedge clk); valid=0;
            repeat(10) begin
                if(c==7 && dut.state==10) reset=1;
                @(negedge clk);
            end
        end
        if(mono_valid!==0 || fault!==0) $fatal(1,"reset in flight");
        reset=0;
        for(i=0;i<6;i=i+1) for(c=0;c<8;c=c+1) begin
            channel=c; valid=1; pcm=-12345;
            @(negedge clk); valid=0;
            repeat(10) @(negedge clk);
            if(c==7 && (mono_valid!==1 || mono_index!==i ||
               $signed(mono)!==(i<4 ? 0 : -12345))) $fatal(1,"stale history");
        end
        $finish;
    end
endmodule
