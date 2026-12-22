"""Verificar las muestras de iluminación en las dos arquitecturas de macOS."""
from pathlib import Path
import tempfile
import subprocess
import unittest

HERE=Path(__file__).resolve().parent

class AtmosphereSample(unittest.TestCase):
    def test_control(self):
        with tempfile.TemporaryDirectory() as work:
            exe=Path(work)/'clock'
            cmd=['/usr/bin/clang','-Wall','-Wextra','-Werror','-fobjc-arc','-fblocks','-I',HERE.parents[1]/'Developer/AppEntry/Native',HERE/'test_atmosphere_sample.m']
            subprocess.run(cmd+['-arch','x86_64','-fsyntax-only'],check=True)
            subprocess.run(cmd+['-framework','Cocoa','-o',exe],check=True)
            log=subprocess.run([exe],check=True,timeout=10,capture_output=True,text=True).stderr
            for mode in ('editor','city'):
                self.assertIn('FSE_SAMPLE mode='+mode+' templates=3b2b81c9,52c5193f factors=0.777778',log)

if __name__=='__main__':
    unittest.main()
