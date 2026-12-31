"""Run the transaction against the real block algorithm and file-backed NOR."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import voice as v


class Programmer(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.work = Path(tmp.name)
        self.stock = bytes(v.PAYLOAD).ljust(v.SIZE, b"\xff")
        self.target = b"T" * v.PAYLOAD + self.stock[v.PAYLOAD:]
        self.device = self.work / "sim.bin"
        self.device.write_bytes(self.stock)
        self.mac = "02:00:00:00:00:01"
        self.backup = self.work / "backup"
        (self.work / "stock.bin").write_bytes(self.stock)
        (self.work / "target.bin").write_bytes(self.target)
        (self.work / "flash").symlink_to(v.BIN / "sim")
        for name, value in dict(BIN=self.work, STOCK=v.digest(self.stock),
                                CUSTOM=v.digest(self.target)).items():
            p = patch.object(v, name, value)
            p.start()
            self.addCleanup(p.stop)
        for name in ("bridge", "reload_fpga", "stock_boot", "power", "custom_boot"):
            p = patch.object(v, name)
            setattr(self, name, p.start())
            self.addCleanup(p.stop)

    def run_action(self, name):
        v.transaction(self.work, name)

    def test_backup(self):
        self.run_action("backup")
        v.save_backup(self.backup, self.mac, self.work)
        self.assertEqual(v.load_backup(self.backup, self.mac), self.stock)
        with self.assertRaises(ValueError):
            v.load_backup(self.backup, "02:00:00:00:00:02")
        (self.backup / "flash.bin").write_bytes(self.target)
        with self.assertRaises(ValueError):
            v.load_backup(self.backup, self.mac)
        (self.work / "second.bin").write_bytes(self.target)
        with self.assertRaisesRegex(ValueError, "disagree"):
            v.save_backup(self.backup, self.mac, self.work)

    def test_install_and_independent_restore(self):
        self.run_action("install")
        self.assertEqual(self.device.read_bytes(), self.target)
        self.assertEqual(self.custom_boot.call_count, 2)
        (self.work / "started").unlink()
        (self.work / "target.bin").unlink()
        self.stock_boot.reset_mock()
        self.run_action("restore")
        self.assertEqual(self.stock_boot.call_count, 2)
        self.assertEqual(self.device.read_bytes(), self.stock)

    def test_page_failure(self):
        with patch.dict(os.environ, FAIL_PAGE="300"), self.assertRaises(subprocess.CalledProcessError) as err:
            self.run_action("install")
        self.assertEqual(err.exception.returncode, 13)
        self.assertEqual(self.device.read_bytes(), self.stock)
        self.assertEqual(self.bridge.call_count, 2)

    def test_second_boot_failure(self):
        self.custom_boot.side_effect = [None, ValueError("bad boot")]
        with self.assertRaisesRegex(ValueError, "bad boot"):
            self.run_action("install")
        self.assertEqual(self.device.read_bytes(), self.stock)

    def test_power_loss_and_later_restore(self):
        self.bridge.side_effect = [None, ValueError("low voltage")]
        with patch.dict(os.environ, FAIL_PAGE="300"), self.assertRaisesRegex(ValueError, "low voltage"):
            self.run_action("install")
        self.assertNotEqual(self.device.read_bytes(), self.stock)
        self.assertEqual(self.device.read_bytes()[:65536], self.stock[:65536])
        self.bridge.side_effect = None
        (self.work / "started").unlink()
        self.run_action("restore")
        self.assertEqual(self.device.read_bytes(), self.stock)

    def test_unexpected_contents(self):
        for offset, action in [(0, "install"), (v.SIZE-1, "restore")]:
            damaged = bytearray(self.stock)
            damaged[offset] ^= 1
            self.device.write_bytes(damaged)
            with self.assertRaises(subprocess.CalledProcessError):
                self.run_action(action)
            self.assertFalse((self.work / "started").exists())
            self.assertEqual(self.device.read_bytes(), damaged)

    def test_bit(self):
        header = bytes.fromhex("00090ff00ff00ff00ff0000001")
        header += b"a\0\1x" + b"b\0\x0c6slx9ftg256\0c\0\1xd\0\1xe"
        bit = header + v.PAYLOAD.to_bytes(4, "big") + self.target[:v.PAYLOAD]
        self.assertEqual(v.image(bit), self.target)
        for bad in (bit[:-1], bit + b"x", bit.replace(b"lx9", b"lx4"), bit[:-1]+b"Z", b""):
            with self.assertRaises(ValueError):
                v.image(bad)

    def test_wrong_live_board(self):
        from argparse import Namespace
        from contextlib import nullcontext
        bridge = self.work / "bridge"
        bridge.write_bytes(b"fixture")
        args = Namespace(action="backup", bridge=bridge, device=self.mac, backup=self.work / "fresh")
        with patch.object(v, "BRIDGE", v.digest(b"fixture")), patch.object(v, "preflight"), \
                patch("builtins.open", return_value=nullcontext(1)), patch("fcntl.flock"), \
                patch.object(v, "identify", return_value="02:00:00:00:00:02"), \
                patch.object(v, "release") as cleanup, self.assertRaisesRegex(ValueError, "Connected board"):
            v.execute(args, self.work)
        cleanup.assert_called_once()
        self.bridge.assert_not_called()

    def test_helper_requires_consent(self):
        for action in ("install", "restore"):
            result = subprocess.run([self.work / "flash", action], cwd=self.work)
            self.assertEqual(result.returncode, 2)
        self.assertFalse((self.work / "started").exists())

    def test_unapproved_bridge(self):
        from argparse import Namespace
        bridge = self.work / "bridge"
        bridge.write_bytes(b"unknown")
        args = Namespace(action="restore", bridge=bridge, device=self.mac)
        with patch.object(v, "preflight") as check, self.assertRaisesRegex(ValueError, "bridge"):
            v.execute(args, self.work)
        check.assert_not_called()
