#!/usr/bin/env bash
# Explicit operator step for the local SQLite file, after the platform created
# its tables: apply the starter catalog and the welcome project. Application
# startup never seeds data, and INSERT OR IGNORE keeps operator-edited
# definitions. The generated columns an older MySQL deployment needed are not
# part of this file: SQLite reads those values from the JSON payloads.
set -euo pipefail
cd "$(dirname "$0")/.."
set -a
if [[ -f .env ]]; then source .env; fi
set +a
python3 - <<'PY'
import os, pathlib, sqlite3, sys

data_dir = os.environ.get('AGENTFLOW_DATA_DIR') or os.environ.get('LOOPFORGE_DATA_DIR') or '.data'
database = pathlib.Path(data_dir) / 'museloop.db'
if not database.exists():
    sys.exit(f'{database} does not exist yet. Start the platform once so it creates the file, then retry.')
connection = sqlite3.connect(database)
try:
    for script in sorted(pathlib.Path('migrations/seed').glob('*.sql')):
        connection.executescript(script.read_text(encoding='utf-8'))
        print(f'Applied {script}')
    connection.commit()
finally:
    connection.close()
PY
