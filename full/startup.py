"""Patch only the disposable upstream config RAM copy, before synthesis."""
from pathlib import Path
p = Path('rtl/wb_bram/bram.v')
s = p.read_text()
s=s.replace("output reg [DATA_WIDTH-1:0] wb_dat_o", "output wire [DATA_WIDTH-1:0] wb_dat_o")
lo = s.index('// read/write port A')
hi = s.index('// read port B')
s = s[:lo]+'''// Spartan-6 9K block RAM power-up contents are unreliable. Write the
  // register file after configuration, even when external reset stays low.
  // Leave scratch addresses above 12 under the upstream RAM initialization.
  // Repeat word zero through the initial clock startup interval.
  reg [9:0] settle = 0;
  always @(posedge clk) begin
    if (resetn) settle <= 0;
    else if (!(&settle)) settle <= settle + 1'b1;
  end
  reg [3:0] boot = 0;
  wire loading = boot < 13;
  function [DATA_WIDTH-1:0] boot_word;
    input [3:0] index;
  begin
    case (index)
       0: boot_word = VERSION[63:48];
       1: boot_word = VERSION[47:32];
       2: boot_word = VERSION[31:16];
       3: boot_word = VERSION[15:0];
       4: boot_word = CLKFX_DIVIDE;
       5: boot_word = CLKFX_MULTIPLY;
       6: boot_word = DECIMATION_RATIO;
       7: boot_word = DATA_GAIN_DEFAULT;
       8: boot_word = VOLUMEN_INIT;
       9: boot_word = BIT_FRAME_N;
      11: boot_word = 1;
      default: boot_word = 0;
    endcase
  end
  endfunction
  always @(posedge clk) begin
    // The counter advances without a reset pulse.
    if (resetn) boot <= 0;
    else if (loading && (&settle)) boot <= boot + 1'b1;
  end

  wire [MEM_ADDR_WIDTH-1:0] address = loading ? boot : wb_adr_i[MEM_ADDR_WIDTH-1:0];
  // Keep a synchronous RAM output so XST can use a dedicated block.
  reg [DATA_WIDTH-1:0] ram_q, identity_q;
  reg select_identity;
  assign wb_dat_o = select_identity ? identity_q : ram_q;
  always @(posedge clk) begin
    wb_ack_o <= !loading && (wb_wr || wb_rd);
    if (loading || (wb_wr && address >= 6))
      ram[address] <= loading ? boot_word(boot) : wb_dat_i;
    // Identity and clock parameters describe the hardware and are read-only.
    ram_q <= ram[address];
    identity_q <= boot_word(address[3:0]);
    select_identity <= address < 6;
  end

  '''+s[hi:]
s=s.replace("    else begin\n      case(state)", """    else if (loading)
      state <= (boot == 12) ? S_UPDATE : S_IDLE;
    else begin
      case(state)""")
s=s.replace("      if(update_enable)", "      if(!loading && update_enable)")
p.write_text(s)

# Keep both SPI slaves deselected if either master is held in reset.
p = Path('voice.ucf')
lines = p.read_text().splitlines(True)
p.write_text(''.join(line.replace(';', ' | PULLUP;', 1) if line.startswith(('NET "esp_ss"', 'NET "rpi_ss"')) else line for line in lines))
