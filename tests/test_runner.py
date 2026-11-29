"""Check Lua search paths used by the focused test runner."""

import os
import runpy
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
