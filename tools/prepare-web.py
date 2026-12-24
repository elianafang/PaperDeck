"""Build static routes. /app/ remains a local backup recovery page."""
import subprocess,sys
from pathlib import Path
subprocess.run([sys.executable,'-B','locales/build.py','site'],cwd=Path(__file__).resolve().parents[1],check=True)
