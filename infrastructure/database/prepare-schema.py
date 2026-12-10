#!/usr/bin/env python3
"""Package the canonical database SQL under infrastructure for deployment."""

import hashlib
import json
from pathlib import Path
import shutil


root = Path(__file__).resolve().parent
source = root.parents[1] / 'database' / 'sql'
target = root / 'schema'
target.mkdir(exist_ok=True)
files = sorted(source.glob('*.sql'))
if not files or files[-1].name != '99_validation.sql':
    raise SystemExit('Canonical schema source is missing or incomplete.')
for obsolete in target.glob('*.sql'):
    if not (source / obsolete.name).exists():
        obsolete.unlink()
manifest = {}
for path in files:
    shutil.copy2(path, target / path.name)
    manifest[path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
(root / 'schema-manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
print(f'Prepared {len(files)} canonical schema files.')
