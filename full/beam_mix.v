
// Subtract k/4 of a simultaneous reference. Keep two guard bits through
// the subtraction. Arithmetic shift rounds down, then clamp to signed PCM.
module beam_mix(input clk, reset, valid, input [8:0] idx,
    input signed [15:0] speech, tv, input [1:0] k,
    output reg out_valid, output reg [8:0] out_idx,
    output reg signed [15:0] result);
    reg signed [17:0] scaled, direct;
    reg signed [18:0] delta;
    reg [8:0] i0, i1;
    reg v0, v1;
    always @(posedge clk) begin
        scaled <= tv * $signed({1'b0,k});
        direct <= {speech,2'b00};
        delta <= direct - scaled;
        if (delta[18:17] == 2'b01) result <= 16'h7fff;
        else if (delta[18:17] == 2'b10) result <= 16'h8000;
        else result <= delta[17:2];
        i0 <= idx;
        i1 <= i0;
        out_idx <= i1;
        v0 <= !reset && valid;
        v1 <= !reset && v0;
        out_valid <= !reset && v1;
    end
endmodule
