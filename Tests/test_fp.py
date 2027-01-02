#!/usr/bin/env python3
"""The external benchmark groups real processes, including helpers started from the same executable."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class FootprintTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        cls.directory = Path(folder.name)
        cls.fp = cls.directory / "fp"
        subprocess.run(["xcrun", "swiftc", ROOT / "scripts/perf/fp.swift", "-o", cls.fp], check=True)
        # Wait for stdin to close so the sampler sees each child after exec.
        subprocess.run(["xcrun", "clang", "-x", "c", "-", "-o", cls.directory / "child"], check=True,
                       input=b'#include <stdio.h>\nint main(void) { puts("ready"); fflush(stdout); getchar(); }\n')

    def sample(self, pid, *args):
        return json.loads(subprocess.check_output([self.fp, str(pid), *args]))

    def child(self, name, *args):
        path = self.directory / name
        if not path.exists():
            shutil.copy(self.directory / "child", path)
        process = subprocess.Popen([path, *args], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.addCleanup(process.communicate)
        self.assertEqual(process.stdout.readline(), b"ready\n")
        return process.pid

    def test_tree_uses_chromium_roles_and_counts_the_root_once(self):
        self.child("Cra Helper (Aperitif Renderer)", "--type=renderer")
        self.child("Cra Helper (Aperitif)", "--type=gpu-process")
        self.child("Cra Helper (Aperitif)", "--type=utility")
        self.child("sidecar", "--type=renderer")
        tree = self.sample(os.getpid())
        for field in ("kindsMB", "kindsCpuNs", "kindsWk"):
            self.assertTrue({"browser", "renderer", "gpu", "utility", "other:sidecar"} <= tree[field].keys(), tree[field])
        self.assertAlmostEqual(sum(tree["kindsMB"].values()), tree["fpMB"])
        self.assertAlmostEqual(sum(tree["kindsCpuNs"].values()), tree["cpuNs"], delta=1)
        self.assertEqual(sum(tree["kindsWk"].values()), tree["wakeups"])
        alone = self.sample(os.getpid(), "--self")
        self.assertEqual(alone["procs"], 1)
        self.assertEqual(list(alone["kindsMB"]), ["browser"])

    def test_single_helper_and_older_names(self):
        gpu = self.child("Cra Helper (Aperitif)", "--type=gpu-process")
        self.assertEqual(list(self.sample(gpu, "--self")["kindsMB"]), ["gpu"])
        for name, role in [("Cra Helper (Renderer)", "renderer"), ("Cra Helper (GPU)", "gpu"),
                           ("Cra Helper (Plugin)", "plugin"), ("Cra Helper (Aperitif GPU)", "gpu"),
                           ("Cra Helper (Aperitif Renderer)", "renderer")]:
            with self.subTest(name=name):
                self.assertEqual(list(self.sample(self.child(name), "--self")["kindsMB"]), [role])


if __name__ == "__main__":
    unittest.main()
