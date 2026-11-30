"""Check Lua search paths used by the focused test runner."""

import os
import runpy
import subprocess
import sys
import unittest
from pathlib import Path
from unittest.mock import patch


class TestLuaPaths(unittest.TestCase):
    def test_preserves_existing_search_paths(self):
        runner = runpy.run_path("runtests")
        local_lua = Path.home() / ".local" / "share" / "lua" / "5.1"
        local_lib = Path.home() / ".local" / "lib" / "lua" / "5.1"
        for existing, suffix in (
            (None, ";;"),
            ("", ";"),
            ("/custom/?", ";/custom/?"),
            (";/custom/?", ";/custom/?"),
            (";;/custom/?", ";;/custom/?"),
        ):
            with self.subTest(existing=existing):
                with patch.dict(os.environ), patch.object(
                    sys, "argv", ["runtests"]
                ), patch.object(Path, "is_dir", return_value=True), patch(
                    "subprocess.call", return_value=0
                ) as call:
                    for name in ("LUA_PATH", "LUA_CPATH"):
                        if existing is None:
                            os.environ.pop(name, None)
                        else:
                            os.environ[name] = existing
                    self.assertEqual(runner["main"](), 0)
                    env = call.call_args.kwargs["env"]
                    self.assertEqual(
                        env["LUA_PATH"],
                        f"{local_lua}/?.lua;{local_lua}/?/init.lua{suffix}",
                    )
                    self.assertEqual(env["LUA_CPATH"], f"{local_lib}/?.so{suffix}")

    def test_full_entrypoint_runs_runner_tests(self):
        with patch.object(sys, "argv", ["runtests"]):
            with patch("subprocess.run") as run:
                run.return_value.returncode = 0
                with patch("subprocess.call", return_value=0):
                    with self.assertRaises(SystemExit) as result:
                        runpy.run_path("runtests", run_name="__main__")
        self.assertEqual(result.exception.code, 0)
        run.assert_called_once_with(
            [
                sys.executable,
                "-m",
                "unittest",
                "discover",
                "-s",
                "tests",
                "-p",
                "test_runner.py",
            ],
            check=True,
        )

    def test_focused_runner_tests_do_not_run_lua(self):
        with patch.object(sys, "argv", ["runtests", "tests/test_runner.py"]):
            with patch("subprocess.run") as run, patch("subprocess.call") as call:
                run.return_value.returncode = 0
                with self.assertRaises(SystemExit) as result:
                    runpy.run_path("runtests", run_name="__main__")
        self.assertEqual(result.exception.code, 0)
        run.assert_called_once()
        call.assert_not_called()

    def test_failing_runner_tests_stop_lua(self):
        failure = subprocess.CalledProcessError(1, "unittest")
        with patch.object(sys, "argv", ["runtests"]):
            with patch("subprocess.run", side_effect=failure) as run:
                with patch("subprocess.call") as call:
                    with self.assertRaises(SystemExit) as result:
                        runpy.run_path("runtests", run_name="__main__")
        self.assertEqual(result.exception.code, 1)
        run.assert_called_once()
        call.assert_not_called()
