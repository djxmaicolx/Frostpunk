"""Comprobar el integrador de cámara sin ejecutar Frostpunk."""
from pathlib import Path
import subprocess
import tempfile
import unittest


class Motion(unittest.TestCase):
    def test_motion(self):
        source = Path(__file__).with_suffix('.c')
        with tempfile.TemporaryDirectory() as work:
            program = Path(work)/'motion'
            subprocess.run(['clang', '-std=c11', '-Wall', '-Wextra', '-Werror', '-pedantic',
                            str(source), '-o', str(program)], check=True)
            subprocess.run([str(program)], check=True)


if __name__ == '__main__':
    unittest.main()
