#!/bin/sh
set -eu
# JSON is pgAdmin configuration only, never application data.
/venv/bin/python3 - <<'PY'
import json, os
from pathlib import Path
passfile = Path('/var/lib/pgadmin/storage') / os.environ['PGADMIN_DEFAULT_EMAIL'].replace('@', '_') / '.pgpass'
server = {'Name': 'PostgreSQL 17', 'Group': 'Databases', 'Host': 'postgres',
          'Port': 5432, 'MaintenanceDB': os.environ['POSTGRES_DB'],
          'Username': os.environ['POSTGRES_USER'], 'SSLMode': 'prefer',
          'PassFile': str(passfile)}
Path('/tmp/servers.json').write_text(json.dumps({'Servers': {'1': server}}))
def escape(value):
    return value.replace('\\', '\\\\').replace(':', '\\:')
p = Path('/tmp/pgpass')
p.write_text(':'.join(escape(v) for v in ['postgres', '5432', '*', os.environ['POSTGRES_USER'], os.environ['POSTGRES_PASSWORD']]) + '\n')
p.chmod(0o600)
passfile.parent.mkdir(parents=True, exist_ok=True)
passfile.write_text(p.read_text())
passfile.chmod(0o600)
PY
exec /entrypoint.sh
