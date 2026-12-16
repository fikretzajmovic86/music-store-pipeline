# Learning log

## Day 1 (Wed 16 Dec 2026)

**Done**
- Self-check: SQL pass, Git pass, Python partly, command line partly. Filled in the "Start" column of the self-assessment (notes/self-assessment.md).
- Set up the project: public repo `music-store-pipeline`, uv, DuckDB CLI 2.0.1, Python 3.12 virtual environment with duckdb 2.0.1, requests and pytest.
- Created the folder layout, `requirements.txt` and `.gitignore`, and pushed the first commit to `main`.
- Downloaded `Chinook_Sqlite.sqlite` (v1.4.5) into `data/` and created the branch `p1-music-store`.

**Learned**
- `PATH` decides which program runs when several versions are installed. `which -a` lists all of them in order. On my Mac, a mise shim comes before the new uv in `~/.local/bin` and the Homebrew uv.
- `git config --show-origin` shows which config file a setting comes from. My work email comes from `~/.gitconfig-symphony` through `includeIf`.
- The DuckDB CLI and the Python package must be the same version, because a database file written by a newer version cannot be opened by an older one.
- `.gitignore` must exist before the first commit, so that `.venv/` and `data/` never reach the repository.

**Got stuck on**
- The warning that uv was "shadowed" by other commands in `PATH`. Solved by checking `which -a uv` and `uv --version`. I left mise and Homebrew unchanged because the client project may need them.
- Finding the Chinook file: it is a release asset, not a file in the repository code.

**Tomorrow (Day 2)**
- P1 steps 2 and 3: write `scripts/load_chinook.sql`, load 9 tables into `raw`, check the row counts, profile the tables and draw `docs/source-model.md`.
- Start questions 1 to 9.
- Catch-up: SQLBolt lessons 1 to 12.