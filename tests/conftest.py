import sys
from pathlib import Path

# Make scripts/ importable as modules in the tests (e.g. `import ingest_rates`).
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
