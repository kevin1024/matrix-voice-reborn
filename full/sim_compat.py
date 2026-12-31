"""Icarus 13 requires declarations before use. Only edit the simulation copy."""
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
def move(file, before, *patterns):
    path = root/file
    text = path.read_text()
    declarations = []
    for pattern in patterns:
        line, = re.findall(pattern, text, re.M)
        text = text.replace(line,'',1)
        declarations.append(line)
    pos = text.index(before)
    path.write_text(text[:pos]+'\n'.join(declarations)+'\n'+text[pos:])

p = root/'system.v'
p.write_text(p.read_text().replace('wire dac_mute,dac_hp_nspk,dac_fifo_flush;', 'wire dac_fifo_flush;'))
move('system.v','  assign ESP_RX',r'^  reg.* count;',r'^  wire clk ;')
move('rtl/wb_spi_slave/wb_spi_slave.v','  reg [3:0] state',r'^  reg rd_nwr;')
move('rtl/wb_gpio/wb_gpio.v','  initial begin',r'^ +reg .*core_clk_bank;')
for module in ['wb_gpio','timer','timer_core']:
    move('rtl/wb_gpio/'+module+'.v','endmodule',r'^ *initial begin\n(?:[^\n]*\n)*? *end *$')
