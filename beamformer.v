// Passive tap on the interleaved FIR writes. Synchronous active-high reset.
// Accept channels 0..7 in order. targets[15:0] is channel 0, signed Q2.14.
// Present all eight targets on channel 0 of sample 0. No output backpressure.
module beamformer(
    input clk, input reset,
    input valid, input [2:0] channel, input signed [15:0] pcm,
    input [127:0] targets,
    output ready, output reg fault,
    output reg mono_valid, output reg signed [15:0] mono,
    output reg [8:0] mono_index
);
    reg [3:0] state;
    reg [2:0] ch;
    reg [8:0] index;
    reg [3:0] filled;
    reg [127:0] frame_targets;
    reg signed [15:0] history [0:63];
    reg signed [24:0] phase [0:7]; // signed samples with 23 fractional bits
    reg signed [16:0] step [0:7];
    reg signed [18:0] sum;
    assign ready = state == 0 && !fault && !reset;
    // Stage the target mux, phase RAM and separate add/subtract paths.
    reg signed [15:0] target;
    reg signed [24:0] delay_now, next_phase;
    reg signed [16:0] old_step, increment;
    wire signed [16:0] previous = {delay_now[24],delay_now[24:9]};
    wire [2:0] age = 3'd4 + {delay_now[24],delay_now[24:23]};
    reg [2:0] slot_a, slot_b;
    reg have_a, have_b;
    reg signed [15:0] newer, older, origin;
    reg signed [16:0] difference;
    reg signed [14:0] fraction;
    reg signed [31:0] multiply, product;
    reg signed [17:0] integral;
    reg residue;
    reg signed [15:0] interpolated;
    reg signed [18:0] total;
    wire signed [18:0] biased = total + (total[18] ? 19'sd7 : 19'sd0);

    // Register the write enable before driving both history RAM copies.
    // ch and index stay stable through state 1. The first consumed read
    // is later, when state 4 captures the output of state 3.
    reg write_history;
    reg signed [15:0] history_pcm;
    always @(posedge clk) begin
        write_history <= valid && ready && channel == ch;
        history_pcm <= pcm;
        if (write_history) history[{ch,index[2:0]}] <= history_pcm;
    end

    // Free-running stages let XST pack registers into the DSP48A1.
    // Only the scheduled result is consumed. Reset discards in-flight work.
    always @(posedge clk) begin
        target <= frame_targets[ch*16 +: 16];
        delay_now <= filled == 0 ? 25'sd0 : phase[ch];
        old_step <= step[ch];
        increment <= index == 0 ? $signed({target[15],target}) - previous : old_step;
        next_phase <= delay_now + increment;
        slot_a <= index[2:0] - age;
        slot_b <= index[2:0] - age - 3'd1;
        have_a <= filled >= age;
        have_b <= filled > age;
        newer <= have_a ? history[{ch,slot_a}] : 16'sd0;
        older <= have_b ? history[{ch,slot_b}] : 16'sd0;
        difference <= older - newer;
        fraction <= {1'b0,delay_now[22:9]};
        multiply <= difference * fraction;
        product <= multiply;
    end

    always @(posedge clk) begin
        mono_valid <= 0;
        if (reset) begin
            state <= 0;
            ch <= 0;
            filled <= 0;
            index <= 0;
            sum <= 0;
            fault <= 0;
        end else if (valid && (!ready || channel != ch)) begin
            fault <= 1; // fail closed until reset at a known frame boundary
            state <= 0;
        end else case (state)
            0: if (valid) begin
                if (index == 0 && ch == 0) frame_targets <= targets;
                state <= 1;
            end
            // Read the old phase through cycle 4 before writing it back.
            1,2,3: state <= state + 1'b1;
            4: begin
                step[ch] <= increment;
                phase[ch] <= next_phase;
                origin <= newer;
                state <= 5;
            end
            5,6: state <= state + 1'b1;
            7: begin
                // Floor the product first. Adding an integer cannot change
                // its fractional residue. Adjust negative results toward zero.
                integral <= $signed(product[31:14]) + origin;
                residue <= |product[13:0];
                state <= 8;
            end
            8: begin
                interpolated <= integral[15:0] + (integral[17] && residue);
                state <= 9;
            end
            9: begin
                total <= sum + interpolated;
                state <= 10;
            end
            10: begin
                if (ch == 7) begin
                    mono <= biased >>> 3;
                    mono_valid <= 1;
                    mono_index <= index;
                    index <= index + 1'b1;
                    if (filled < 8) filled <= filled + 1'b1;
                    sum <= 0;
                end else sum <= total;
                ch <= ch + 1'b1;
                state <= 0;
            end
        endcase
    end
endmodule
