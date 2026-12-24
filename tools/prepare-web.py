"""Build the localized website and iOS web app from the shared sources."""
import subprocess
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
for args in [
    ['clients/tools/prepare.py', 'web', 'site/app'],
    ['locales/build.py', 'site'],
]:
    subprocess.run([sys.executable, '-B', *args], cwd=root, check=True)
