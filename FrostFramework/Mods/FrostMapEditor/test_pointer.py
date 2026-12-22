"""Simular botones de Liquid y proyección del arrastre sobre una superficie Retina."""
from pathlib import Path
import tempfile
import subprocess
import unittest

HERE=Path(__file__).resolve().parent


class PointerTests(unittest.TestCase):
    def test_surface(self):
        with tempfile.TemporaryDirectory() as name:
            folder=Path(name)
            # La prueba proporciona su propio motor y sus propios rectángulos.
            (folder/'NativeTools.h').write_text('#pragma once\n')
            (folder/'NativeBuild.h').write_text('#pragma once\n')
            (folder/'DockText.h').write_text('#pragma once\n')
            (folder/'Construction.h').write_bytes((HERE/'Construction.h').read_bytes())
            (folder/'test_pointer.m').write_bytes((HERE/'test_pointer.m').read_bytes())
            args=['/usr/bin/clang','-I',HERE,'-Wall','-Wextra','-Werror','-fobjc-arc','-fblocks',folder/'test_pointer.m']
            subprocess.run(args+['-arch','x86_64','-fsyntax-only'],check=True)
            subprocess.run(args+['-framework','Cocoa','-o',folder/'pointer'],check=True)
            subprocess.run([folder/'pointer'],check=True)


if __name__=='__main__':
    unittest.main()
