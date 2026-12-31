"""Run only after the operator confirms both agreements in workflow dispatch."""
from pathlib import Path
import pexpect

Path("webpack.txt").write_text("""destination_dir=/opt/Xilinx
copy_preferences=N
use_multiple_cores=Y
application=Acquire or Manage a License Key::0
package=ISE WebPACK::1
application=setupEnv.sh::0
application=Install Linux System Generator Info XML::0
application=Ensure Linux System Generator Symlinks::0
application=Install Cable Drivers::0
""")
child = pexpect.spawn("./bin/lin64/batchxsetup", ["--batch", "webpack.txt"],
                      encoding="utf-8", codec_errors="replace", timeout=900)
# The installer paginates thousands of lines. Only send after a matched prompt.
child.delaybeforesend = 0.001
prompts = 0
while True:
    choice = child.expect([r"Press Enter key to continue [^:]*:",
                           r'I accept and agree to the terms and conditions above. Enter "Y" to accept or "N" to reject:',
                           r"Installation is complete\.", pexpect.EOF])
    if choice == 0:
        child.send("\r")
    elif choice == 1 and prompts < 2:
        prompts += 1
        child.send("Y\r")
    elif choice == 2 and prompts == 2:
        child.expect(pexpect.EOF)
        child.close()
        if child.exitstatus != 0:
            raise SystemExit("Installer exited unsuccessfully")
        break
    else:
        raise SystemExit("Unexpected installer response")
