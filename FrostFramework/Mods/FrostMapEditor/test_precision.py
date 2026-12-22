"""Contrato del inspector de Liquid sin panel ni ventana de macOS."""
from pathlib import Path
import tempfile
import subprocess
import unittest


class Precision(unittest.TestCase):
    def test_controls(self):
        src=Path(__file__).with_suffix('.m')
        with tempfile.TemporaryDirectory() as work:
            exe=Path(work)/'precision'
            args=['/usr/bin/clang','-Wall','-Wextra','-Werror','-fobjc-arc','-fblocks',src]
            subprocess.run(args+['-arch','x86_64','-fsyntax-only'],check=True)
            subprocess.run(args+['-framework','Cocoa','-o',exe],check=True)
            subprocess.run([exe],check=True)


if __name__=='__main__':
    unittest.main()
