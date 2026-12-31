#!/usr/bin/env python3
"""Experimental Pi 4B programmer for a single MATRIX Voice ESP32 configuration."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time

BIN = Path(__file__).resolve().parents[1] / "build/programmer"
SIZE = 8 << 20
PAYLOAD = 341160
STOCK = "dc3cd1455cc16d086e75e197ad785f2b700d92b4213f3d87ce0a11b2ee98d232"
CUSTOM = "73f6df737a1dd11f8d0a4b780565c98ee5bb858d1e3cfbda4a0b82537a406015"
BRIDGE = "1da8e1a063b494e942447894da53a35986e3c52b948ddbc39483e169f25ed51a"
MAC = r"(?:[0-9a-f]{2}:){5}[0-9a-f]{2}"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def image(data):
    header = bytes.fromhex("00090ff00ff00ff00ff0000001")
    require(data.startswith(header), "Invalid BIT header")
    i = len(header)
    for tag in b"abcd":
        require(data[i:i+1] == bytes([tag]), "Malformed BIT metadata")
        n = int.from_bytes(data[i+1:i+3], "big")
        if tag == ord("b"):
            require(data[i+3:i+3+n] == b"6slx9ftg256\0", "Wrong FPGA part")
        i += 3 + n
    require(data[i:i+5] == b"e" + PAYLOAD.to_bytes(4, "big")
            and len(data) == i + 5 + PAYLOAD, "Invalid BIT payload length")
    raw = data[i+5:].ljust(SIZE, b"\xff")
    require(digest(raw) == CUSTOM, f"Unapproved flash payload {digest(raw)}")
    return raw


def manifest(mac):
    return {"device": mac, "bytes": SIZE, "sha256": STOCK, "format": 1}


def load_backup(directory, mac):
    require(json.loads((directory / "manifest.json").read_text()) == manifest(mac),
            "Backup identity or metadata mismatch")
    raw = (directory / "flash.bin").read_bytes()
    require(len(raw) == SIZE and digest(raw) == STOCK, "Invalid stock backup")
    return raw


def save_backup(directory, mac, work):
    raw = (work / "first.bin").read_bytes()
    require(raw == (work / "second.bin").read_bytes(), "Flash reads disagree")
    require(len(raw) == SIZE and digest(raw) == STOCK, "Unrecognized stock flash")
    directory.mkdir(mode=0o700)
    for name, data in [("flash.bin", raw), ("manifest.json", json.dumps(manifest(mac)).encode())]:
        with (directory / name).open("xb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
    for path in (directory, directory.parent):
        fd = os.open(path, os.O_DIRECTORY)
        try:
            os.fsync(fd)
        finally:
            os.close(fd)
    load_backup(directory, mac)


def output(*args):
    return subprocess.check_output(args, text=True, timeout=30).strip()


def power():
    require(output("vcgencmd", "get_throttled") == "throttled=0x0", "Pi power/thermal alert")


def pin(pins, mode, level):
    subprocess.run(["pinctrl", "set", pins, mode, level], check=True, timeout=5)


def identify():
    pin("8", "op", "dh")
    pin("10,11", "op", "dl")
    pin("24", "op", "dl")
    pin("25", "op", "dl")
    time.sleep(.15)
    pin("25", "op", "dh")
    time.sleep(.4)
    info = output("esptool.py", "--chip", "esp32", "--port", "/dev/serial0",
                  "--before", "no_reset", "--after", "no_reset", "--no-stub", "read_mac")
    pin("25", "op", "dl")
    pin("24", "op", "dh")
    ids = set(re.findall(r"^mac:\s*(" + MAC + r")\s*$", info.lower(), re.M))
    require(len(ids) == 1, "Cannot identify ESP32")
    return ids.pop()


def release():
    errors = []
    for pins, mode, level in [("17,22,23,27", "ip", "pd"), ("10,11", "ip", "pd"),
                              ("8", "ip", "pu"), ("24", "op", "dh"), ("25", "op", "dl"),
                              ("25", "op", "dh")]:
        try:
            if pins == "25" and level == "dh":
                time.sleep(.15)
            pin(pins, mode, level)
        except (OSError, subprocess.SubprocessError) as exc:
            errors.append(str(exc))
    require(not errors, f"Check GPIO cleanup manually {errors}")


def bridge(work):
    power()
    subprocess.run(["openFPGALoader", "-c", "libgpiod", "-d", "/dev/gpiochip0",
                    "--pins", "23:22:27:17", "--write-sram", "bridge.bit"],
                   cwd=work, check=True, timeout=60)
    pin("17,23,27", "op", "dh")
    power()


def reload_fpga():
    pin("17,22,23,27", "ip", "pd")
    try:
        pin("26", "op", "dl")
        time.sleep(.15)
    finally:
        pin("26", "op", "dh")
    time.sleep(2)


def stock_boot():
    require(output(BIN / "version") == "d2 ba 32 60 0b 00 01 00", "Stock boot check failed")


def custom_boot():
    subprocess.run([BIN / "boot"], check=True, timeout=10)


def program(work, action):
    bridge(work)
    flags = [] if action == "backup" else ["--write"]
    subprocess.run([BIN / "flash", action, *flags], cwd=work, check=True)
    for _ in range(2):
        reload_fpga()
        if action == "install":
            custom_boot()
        else:
            stock_boot()
        power()


def transaction(work, action):
    if action != "restore":
        stock_boot()
    try:
        program(work, action)
    except Exception:
        if action == "install" and (work / "started").exists():
            print("Install failed. Attempting stock recovery.", file=sys.stderr)
            try:
                program(work, "restore")
            except Exception:
                print("Recovery incomplete. Keep backup and run restore once stable.", file=sys.stderr)
                raise
            print("Verified stock recovery.", file=sys.stderr)
        else:
            reload_fpga()
        raise


def preflight():
    require(Path("/proc/device-tree/model").read_bytes().startswith(b"Raspberry Pi 4 Model B"),
            "Requires Raspberry Pi 4 Model B")
    require(Path("/dev/serial0").resolve(strict=True) == Path("/dev/ttyAMA0"), "Wrong UART")
    for cmd in ("pinctrl", "esptool.py", "openFPGALoader", "fuser", "gpiodetect",
                "vcgencmd", BIN / "flash", BIN / "version", BIN / "boot"):
        require(shutil.which(str(cmd)), f"Missing executable {cmd}")
    require(re.search(r"^gpiochip0\s+\[pinctrl-bcm2711\]", output("gpiodetect"), re.M),
            "Unexpected GPIO mapping")
    busy = subprocess.run(["fuser", "/dev/ttyAMA0"], capture_output=True)
    require(busy.returncode == 1 and not busy.stderr, "UART busy or unable to check")
    power()


def execute(args, work):
    if args.action != "identify":
        require(re.fullmatch(MAC, args.device), "Expected ESP32 MAC")
        data = args.bridge.read_bytes()
        require(digest(data) == BRIDGE, "Wrong JTAG bridge")
        (work / "bridge.bit").write_bytes(data)
        if args.action == "backup":
            require(not args.backup.exists() and args.backup.parent.is_dir(),
                    "Use a new backup directory in an existing parent")
        else:
            (work / "stock.bin").write_bytes(load_backup(args.backup, args.device))
        if args.action == "install":
            (work / "target.bin").write_bytes(image(args.image.read_bytes()))
    preflight()
    with open("/dev/gpiomem", "rb+", buffering=0) as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        try:
            mac = identify()
            if args.action == "identify":
                print(mac)
                return
            require(mac == args.device, "Connected board does not match --device")
            transaction(work, args.action)
            if args.action == "backup":
                save_backup(args.backup, mac, work)
        finally:
            release()
    print(f"{args.action} verified")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("identify", help="Reset ESP32 and read its ROM MAC")
    commands.add_parser("inspect", help="Offline payload check").add_argument("image", type=Path)
    old = commands.add_parser("import-backup", help="Offline import of two original stock dumps")
    old.add_argument("--device", required=True, type=str.lower)
    old.add_argument("--backup", required=True, type=Path)
    old.add_argument("dumps", type=Path, help="Directory containing first.bin and second.bin")
    for name in ("backup", "install", "restore"):
        cmd = commands.add_parser(name)
        cmd.add_argument("--device", required=True, type=str.lower)
        cmd.add_argument("--bridge", required=True, type=Path)
        cmd.add_argument("--backup", required=True, type=Path)
        if name != "backup":
            cmd.add_argument("--write", action="store_true", required=True)
        if name == "install":
            cmd.add_argument("--image", required=True, type=Path)
    args = parser.parse_args()
    if args.action == "inspect":
        print("Approved XC6SLX9 flash image", digest(image(args.image.read_bytes())))
        return
    os.umask(0o077)
    if args.action == "import-backup":
        require(re.fullmatch(MAC, args.device), "Expected original ESP32 MAC")
        save_backup(args.backup, args.device, args.dumps)
        print("Stock files verified. Board association supplied manually.")
        return
    for sig in (signal.SIGINT, signal.SIGHUP, signal.SIGTERM):
        signal.signal(sig, signal.SIG_IGN)
    with tempfile.TemporaryDirectory() as directory:
        execute(args, Path(directory))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"Failed — {error}")
