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

## Day 2 (Thu 17 Dec 2026)

**Goals**
- [x] P1 step 2: `scripts/load_chinook.sql`, 9 tables in `raw`, script passes twice in a row
- [x] P1 step 3: profiling and `docs/source-model.md`, row counts match expected results
- [ ] Questions 1 to 9 in `sql/p1/` (whatever is left moves to Friday morning)

**Done**
- Catch-up: SQLBolt lessons 1 to 5, DuckDB "SQLite Extension" page.
- `scripts/load_chinook.sql`: attaches the SQLite file, creates schema `raw`, copies 9 tables.
  Runs twice in a row without errors.
- `docs/source-model.md`: grain, PK, FK, nulls and date ranges for 9 tables, Mermaid diagram.
  All 9 row counts match the expected results. InvoiceLineId is unique (2,240 / 2,240).

**Learned**
- Grain of `InvoiceLine`: one row is one track sold on one invoice (UnitPrice, Quantity).
- Fan-out: joining Invoice to InvoiceLine changes the grain to one row per line, so each
  invoice's `Total` is summed once per line. Check: `COUNT(*)` vs `COUNT(DISTINCT InvoiceId)` after the join.
- `ATTACH` connects the source. `USE` changes the database that statements write to, so it is not used here.
- A statement ends at `;`, not at a new line.
- `'...'` is a string (a file path), `"..."` is an identifier (a table or column name).
- A schema is a named group of tables in a database. The default is `main`.
- Reading a `Parser Error`: `LINE 1` is the first line of the statement, not of the file. `^` points at the problem.
- `CREATE OR REPLACE` instead of `IF NOT EXISTS`: raw must be an exact copy of the source,
  and every run gives the same result (idempotent).
- `SUMMARIZE` profiles a whole table at once, but `approx_unique` is an estimate.
  A primary key is proven with `COUNT(*)` vs `COUNT(DISTINCT ...)`.
- Self-reference: `Employee.ReportsTo` points to `Employee`, like `UIView.superview` is a `UIView`.
- Composite key: in PlaylistTrack, only PlaylistId and TrackId together are unique.

**Got stuck on**
- The docs example uses `ATTACH ... ; USE sakila;`. Its goal is to read a SQLite file, mine is to
  copy it into another database, so `USE` would have sent `CREATE` statements into the SQLite file.
- `AS chinook` on its own line after `;` was a separate statement. The order is path, `AS name`, `(TYPE ...)`.
- `<Album>` placeholders copied literally gave `syntax error at or near "<"`.
- I first thought `Employee.ReportsTo` points to Artist. It points to Employee: the manager is an employee too.

**Tomorrow (Day 3)**
- ___
