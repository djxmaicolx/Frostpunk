"""Terminal output for automatic sessions."""
import contextlib
import io
import sys


def system_language():
    return 'en'


@contextlib.contextmanager
def diagnostics(state):
    with contextlib.redirect_stdout(io.StringIO()) as output:
        try:
            yield
        finally:
            state.setdefault('diagnostics', []).extend(output.getvalue().splitlines())


class ShellOutput:
    'Keep the shell prompt and Lua output intact.'
    banner = {'=' * 48, 'FrostShell v0.1.4-l3b.1', 'FrostFramework | FrostBridge',
              'Frostpunk - Liquid Engine', 'Enter Lua commands directly.',
              'Type :help for shell commands.', 'Type :quit to exit.'}

    def __init__(self, language):
        self.stream = sys.stdout
        self.language = language
        self.starting = True

    def __getattr__(self, key):
        return getattr(self.stream, key)

    def write(self, text):
        if self.starting and (text.strip() in self.banner or not text.strip()):
            return len(text)
        self.starting = False
        self.stream.write(text)
        return len(text)
