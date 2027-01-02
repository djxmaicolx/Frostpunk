"""Fixtures used only by the archived b12 panel tests."""
import hashlib
from pathlib import Path
import subprocess

HERE = Path(__file__).resolve().parent
TOOLS = {'FrostMapEditor': 'Map', 'FrostTrainer': 'Trainer'}
VERSION = '0.1.0'
FRAMEWORK = 'f99d7a32103ceadfd749f5af5aa3c4b9b5619a1203e66519f8076ec44b174c32'


def digest(data):
    return hashlib.sha256(data).hexdigest()


def compile_panel(ident, tool_sha, output):
    if ident not in TOOLS or len(tool_sha) != 64 or bytes.fromhex(tool_sha).hex() != tool_sha:
        raise ValueError('Invalid legacy panel identity.')
    subprocess.run(['zig', 'cc', '-target', 'x86_64-windows-gnu', '-Os', '-s', '-Wall', '-Werror',
                    '-I..', '-shared', '-DTOOL_SHA="' + tool_sha + '"',
                    *(['-DTRAINER'] if ident == 'FrostTrainer' else []),
                    'panel.c', '-lbcrypt', '-luser32', '-lgdi32', '-o', str(output.resolve())],
                   cwd=HERE, check=True)
