// Single 150 MHz domain. Passive FIR tap. No backpressure into raw audio.
// Word addresses relative to 0x5000. See full/README.md for host protocol.
module wb_beam(
    input clk, reset,
    input tap_write, input [15:0] tap_data, input [11:0] tap_addr,
    input stb, cyc, we, input [11:0] addr, input [15:0] wdata,
    output [15:0] rdata, output reg ack
);
    // resetn is normally pulled down on the board. Give the new core
    // an explicit synchronous startup pulse after configuration.
    reg startup = 1'b1;
    always @(posedge clk) startup <= 0;
    wire rst = reset | startup;
    reg valid;
    reg [15:0] pcm;
    reg [11:0] position;
    always @(posedge clk) begin
        valid <= tap_write && !rst;
        pcm <= tap_data;
        position <= tap_addr;
    end
    wire first = valid && position == 0;
    reg [127:0] shadow, committed;
    reg [15:0] requested_id, active_id, published_id, frame_id;
    reg pending, rejected, published, bank;
    wire fault, mono_valid;
`ifdef DUAL_BEAM
    wire primary_fault, primary_valid;
    wire [15:0] primary;
    wire [8:0] primary_idx;
    reg [127:0] tv_shadow, tv_committed;
    reg [2:0] controls, queued, running;
    wire tv_fault, tv_valid;
    wire [15:0] tv;
    wire [8:0] tv_idx;
    reg desync;
    assign fault = primary_fault | tv_fault | desync;
    always @(posedge clk) begin
        if (rst) desync <= 0;
        else if (primary_valid != tv_valid || (primary_valid && primary_idx != tv_idx))
            desync <= 1;
    end
    beamformer tv_core(.clk(clk), .reset(rst), .valid(valid),
        .channel(position[2:0]), .pcm(pcm), .targets(tv_committed),
        .ready(), .fault(tv_fault), .mono_valid(tv_valid),
        .mono(tv), .mono_index(tv_idx));
`endif
    wire [15:0] mono;
    wire [8:0] idx;
    beamformer core(.clk(clk), .reset(rst), .valid(valid),
        .channel(position[2:0]), .pcm(pcm), .targets(committed),
`ifdef DUAL_BEAM
        .ready(), .fault(primary_fault), .mono_valid(primary_valid),
        .mono(primary), .mono_index(primary_idx));
`ifdef ADAPTIVE_BEAM
    reg [1:0] adapt_shadow, adapt_queued, adapt_running;
    wire signed [9:0] adapt_w0,adapt_w1,adapt_w2;
    wire [1:0] adapt_op;
    reg signed [9:0] pub_w0,pub_w1,pub_w2;
    reg [1:0] pub_op;
    always @(posedge clk) begin
        if (rst) begin
            pub_w0 <= 0;
            pub_w1 <= 0;
            pub_w2 <= 0;
            pub_op <= 0;
        end else if (mono_valid && &idx) begin
            pub_w0 <= adapt_w0;
            pub_w1 <= adapt_w1;
            pub_w2 <= adapt_w2;
            pub_op <= adapt_op;
        end
    end
    adaptive_mix mix(clk,rst,primary_valid && tv_valid,primary_idx,
        primary,tv,running[1:0],adapt_running,mono_valid,idx,mono,
        adapt_w0,adapt_w1,adapt_w2,adapt_op);
`else
    beam_mix mix(clk,rst,primary_valid && tv_valid,primary_idx,
        primary,tv,running[1:0],mono_valid,idx,mono);
`endif
`else
        .ready(), .fault(fault), .mono_valid(mono_valid),
        .mono(mono), .mono_index(idx));

`endif
    wire request = cyc && stb && !ack;
    wire write = request && we;
    // Core snapshots committed at first. A simultaneous commit is queued
    // for the following frame. Writes to shadow never alter a queued set.
    always @(posedge clk) begin
        if (rst) begin
            ack <= 0;
`ifdef DUAL_BEAM
`ifdef ADAPTIVE_BEAM
            adapt_shadow <= 0;
            adapt_queued <= 0;
            adapt_running <= 0;
`endif
            tv_shadow <= 0;
            tv_committed <= 0;
            controls <= 0;
            queued <= 0;
            running <= 0;
`endif
            shadow <= 0;
            committed <= 0;
            requested_id <= 0;
            active_id <= 0;
            pending <= 0;
            rejected <= 0;
        end else begin
            ack <= request;
`ifdef DUAL_BEAM
            if (write && addr[11:3] == 9'h003)
                tv_shadow[addr[2:0]*16 +: 16] <= wdata;
            if (write && addr == 12'h007) controls <= wdata[2:0];
            if (first) running <= queued;
`ifdef ADAPTIVE_BEAM
            if (write && addr == 12'h009) adapt_shadow <= wdata[1:0];
            // One frame per request. A stopped host cannot leave learning on.
            if (first) adapt_running <= pending ? adapt_queued : 2'b00;
`endif
`endif
            if (first) begin
                active_id <= requested_id;
                pending <= 0;
            end
            if (write && addr[11:3] == 9'h002)
                shadow[addr[2:0]*16 +: 16] <= wdata;
            if (write && addr == 12'h005) begin
                rejected <= pending && !first;
                if (!pending || first) begin
`ifdef DUAL_BEAM
`ifdef ADAPTIVE_BEAM
                    adapt_queued <= adapt_shadow;
                    adapt_shadow <= 0;
`endif
                    tv_committed <= tv_shadow;
                    queued <= controls;
                    // Hold the previous accepted target, including on a boundary commit.
                    if (!controls[2]) committed <= shadow;
`else
                    committed <= shadow;
`endif
                    requested_id <= wdata;
                    pending <= 1;
                end
            end
        end
    end

    // Alternate banks on the final mono write, independent of the earlier
    // raw IRQ. A stable frame_id around a read guards against bank rollover.
    (* ram_style = "block" *) reg [15:0] samples [0:1023];
    reg [15:0] audio, metadata;
    reg audio_selected;
    wire readable = published && !fault;
    always @(posedge clk) begin
        if (mono_valid && !rst) samples[{bank,idx}] <= mono;
        audio <= samples[{~bank,addr[8:0]}];
        audio_selected <= addr[11:9] == 3'b001 && readable;
        if (rst) begin
            bank <= 0;
            frame_id <= 0;
            published <= 0;
            published_id <= 0;
        end else if (mono_valid && &idx) begin
            bank <= ~bank;
            frame_id <= frame_id + 1'b1;
            published_id <= active_id;
            published <= 1;
        end
        case (addr)
            12'h000: metadata <= 16'hbf01;
            12'h001: metadata <= {12'b0,rejected,pending,fault,readable};
            12'h002: metadata <= frame_id;
            12'h003: metadata <= published_id;
            12'h004: metadata <= active_id;
            12'h005: metadata <= requested_id;
`ifdef DUAL_BEAM
`ifdef ADAPTIVE_BEAM
            12'h008: metadata <= 16'had01;
            12'h009: metadata <= {14'b0,adapt_running};
            12'h00a: metadata <= {{6{pub_w0[9]}}, pub_w0};
            12'h00b: metadata <= {{6{pub_w1[9]}}, pub_w1};
            12'h00c: metadata <= {{6{pub_w2[9]}}, pub_w2};
            12'h00d: metadata <= {14'b0,pub_op};
`endif
            12'h006: metadata <= 16'hdb01;
            12'h007: metadata <= {13'b0,running};
`endif
            default: metadata <= 0;
        endcase
    end
    assign rdata = audio_selected ? audio : metadata;
endmodule
