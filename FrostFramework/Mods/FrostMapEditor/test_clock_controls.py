"""Verificar el reloj del editor en las dos arquitecturas de macOS."""
from pathlib import Path
import tempfile
import subprocess
import unittest

HERE=Path(__file__).resolve().parent

class ClockControls(unittest.TestCase):
    def test_control(self):
        with tempfile.TemporaryDirectory() as work:
            exe=Path(work)/'clock'
            cmd=['/usr/bin/clang','-Wall','-Wextra','-Werror','-fobjc-arc',HERE/'test_clock_controls.m']
            subprocess.run(cmd+['-arch','x86_64','-fsyntax-only'],check=True)
            subprocess.run(cmd+['-framework','Foundation','-o',exe],check=True)
            subprocess.run([exe],check=True,timeout=10)

if __name__=='__main__':
    unittest.main()
