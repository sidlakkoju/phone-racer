#!/usr/bin/env python3
"""Tests for heavy.py. Takes a few seconds and little memory."""
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest

import heavy

GB = heavy.GB
TOOL = str(Path(heavy.__file__).resolve())


class Decision(unittest.TestCase):
    def blocked(self, need, jobs, free, used=lambda pid: 0, limit=4):
        return heavy.blocked_by(need * GB, [(p, r * GB) for p, r in jobs], free * GB, used, limit, 2 * GB)

    def test_starts_with_room(self):
        self.assertIsNone(self.blocked(4, [], 6))

    def test_keeps_the_margin(self):
        self.assertIsNotNone(self.blocked(4, [], 5.9))

    def test_counts_memory_a_new_job_has_not_used_yet(self):
        self.assertIsNotNone(self.blocked(4, [(1, 5)], 10))

    def test_does_not_count_used_memory_twice(self):
        self.assertIsNone(self.blocked(4, [(1, 5)], 6, used=lambda pid: 5 * GB))

    def test_a_job_over_its_reservation_adds_no_room(self):
        self.assertIsNotNone(self.blocked(4, [(1, 1)], 5, used=lambda pid: 9 * GB))

    def test_limits_the_number_of_jobs(self):
        self.assertIsNotNone(self.blocked(0, [(1, 0), (2, 0)], 99, limit=2))


class Command(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.env = dict(os.environ, PHONE_RACER_HEAVY_POOL=self.dir.name, PHONE_RACER_HEAVY_JOBS="1", PHONE_RACER_SPARE_GB="0")
        self.env.pop("PHONE_RACER_HEAVY", None)

    def tearDown(self):
        self.dir.cleanup()

    def start(self, *args, **env):
        return subprocess.Popen([sys.executable, TOOL, "--gb", "0", *args], env=dict(self.env, **env),
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

    def holder(self):
        p = self.start("sh", "-c", "echo up; exec sleep 30")
        self.addCleanup(p.communicate)
        self.addCleanup(p.kill)
        self.assertEqual(p.stdout.readline(), "up\n")
        return p

    def test_passes_the_exit_code_and_arguments(self):
        p = self.start("sh", "-c", 'echo "$1"; exit 7', "x", "a  b")
        self.assertEqual((p.communicate()[0], p.returncode), ("a  b\n", 7))

    def test_second_job_gives_up_without_running(self):
        self.holder()
        p = self.start("--wait", "1", "echo", "ran")
        out, err = p.communicate()
        self.assertEqual((out, p.returncode), ("", 75), err)

    def test_room_returns_when_a_job_is_killed(self):
        first = self.holder()
        second = self.start("echo", "ran")
        time.sleep(1)
        self.assertIsNone(second.poll())
        first.send_signal(signal.SIGKILL)
        self.assertEqual(second.communicate(timeout=15)[0], "ran\n")

    def test_nested_command_does_not_wait_for_its_parent(self):
        p = self.start(sys.executable, TOOL, "--wait", "1", "echo", "ran")
        self.assertEqual(p.communicate(timeout=15)[0], "ran\n")

    def test_moving_the_build_cache_keeps_the_same_pool(self):
        self.holder()
        with tempfile.TemporaryDirectory() as cache:
            p = self.start("--wait", "1", "echo", "ran", PHONE_RACER_CACHE=cache)
            self.assertEqual((p.communicate()[0], p.returncode), ("", 75))

    def test_can_be_turned_off(self):
        self.holder()
        p = self.start("--wait", "1", "echo", "ran", PHONE_RACER_HEAVY="0")
        self.assertEqual(p.communicate()[0], "ran\n")


if __name__ == "__main__":
    unittest.main()
