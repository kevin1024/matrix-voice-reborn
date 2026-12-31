// Three symmetric basis functions centered four samples behind the input.
// One sample per 8+ clocks (the FIR tap supplies at most one per 88).
// 0 fixed/reset, 1 learn with fixed output, 2 frozen cancellation, 3 fixed/reset.
module adaptive_mix(input clk, reset, valid, input [8:0] idx,
    input signed [15:0] speech, tv, input [1:0] k, mode,
    output reg out_valid, output reg [8:0] out_idx,
    output reg signed [15:0] result,
    output reg signed [9:0] w0,w1,w2, output reg [1:0] operation);
    reg signed [15:0] a[0:3], b[0:7];
    reg signed [15:0] x0, x1, x2, target;
    wire signed [16:0] pair1 = b[1] + b[5];
    wire signed [16:0] pair2 = tv + b[7];
    reg signed [25:0] p0,p1,p2,q0,q1,q2;
    reg signed [26:0] subtotal, last;
    reg signed [27:0] total;
    reg signed [18:0] error;
    reg [5:0] pipe;
    reg [8:0] position;
    reg signed [15:0] fixed_pcm;
    wire signed [15:0] fixed_out;
    wire fixed_valid;
    wire [8:0] fixed_index;
    beam_mix fixed_path(clk,reset,valid,idx,speech,tv,k,fixed_valid,fixed_index,fixed_out);

    // Inclusive absolute-value thresholds without negating the minimum PCM.
    function above_floor;
        input signed [15:0] v;
        begin above_floor = v >= 256 || v <= -256; end
    endfunction
    function signed [9:0] update;
        input signed [9:0] w;
        input signed [15:0] v;
        input negative;
        input signed [9:0] bound;
        begin
            update = w;
            if (v >= 64 || v <= -64) begin
                if (v[15] == negative && w < bound) update = w + 1'b1;
                if (v[15] != negative && w > -bound) update = w - 1'b1;
            end
        end
    endfunction

    // Soft knee over the final eighth of each weight range. Reverse
    // the three low index bits to spread shrink steps through the frame.
    wire [2:0] phase = {position[0],position[1],position[2]};
    wire signed [9:0] knee = 224 + {phase,2'b00};
    wire signed [9:0] middle = knee + (knee >>> 1);
    reg shrink0,shrink1,shrink2;
    always @(posedge clk) begin
        shrink0 <= w0 >= knee || w0 <= -knee;
        shrink1 <= w1 >= middle || w1 <= -middle;
        shrink2 <= w2 >= knee || w2 <= -knee;
    end

    integer i;
    always @(posedge clk) begin
        pipe <= {pipe[4:0],valid};
        out_valid <= pipe[5];
        if (valid) begin
            for(i=1;i<4;i=i+1) a[i] <= a[i-1];
            for(i=1;i<8;i=i+1) b[i] <= b[i-1];
            a[0] <= speech;
            b[0] <= tv;
            x0 <= b[3];
            x1 <= pair1[16:1];
            x2 <= pair2[16:1];
            target <= a[3];
            position <= idx;
            operation <= mode;
        end
        if (fixed_valid) fixed_pcm <= fixed_out;
        p0 <= w0*x0;
        p1 <= w1*x1;
        p2 <= w2*x2;
        q0 <= p0;
        q1 <= p1;
        q2 <= p2;
        subtotal <= q0+q1;
        last <= q2;
        total <= subtotal+last;
        error <= target - $signed(total[27:10]);
        if (pipe[5]) begin
            out_idx <= position;
            if (operation != 2) result <= fixed_pcm;
            else if (error > 32767) result <= 16'h7fff;
            else if (error < -32768) result <= 16'h8000;
            else result <= error[15:0];
            if (operation == 0 || operation == 3) begin
                w0 <= 0;
                w1 <= 0;
                w2 <= 0;
            end else if (operation == 1 && (error >= 16 || error <= -16)
                         && (above_floor(x0) || above_floor(x1) || above_floor(x2))) begin
                w0 <= shrink0 ? (w0[9] ? w0+10'sd1 : w0-10'sd1) : update(w0,x0,error[18],256);
                w1 <= shrink1 ? (w1[9] ? w1+10'sd1 : w1-10'sd1) : update(w1,x1,error[18],384);
                w2 <= shrink2 ? (w2[9] ? w2+10'sd1 : w2-10'sd1) : update(w2,x2,error[18],256);
            end
        end
        if (reset) begin
            pipe <= 0;
            out_valid <= 0;
            w0 <= 0;
            w1 <= 0;
            w2 <= 0;
            for(i=0;i<4;i=i+1) a[i] <= 0;
            for(i=0;i<8;i=i+1) b[i] <= 0;
        end
    end
endmodule
