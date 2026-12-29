#!/usr/bin/env python3
"""Ordnet die Lizenzen aller aufgelösten Dart-/Flutter-Pakete ein (nach `flutter pub get`)."""
import collections, json, pathlib, re, urllib.parse

cfg = pathlib.Path('.dart_tool/package_config.json').resolve()


def kind(text):
    u = ' '.join(text.split()).lower()
    for needle, name in (
        ('gnu affero general public license version 3', 'AGPL'),
        # MPL vor LGPL: der MPL-Text nennt die GNU-Lizenzen selbst.
        ('mozilla public license', 'MPL-2.0'),
        ('gnu lesser general public license', 'LGPL'),
        ('gnu general public license version', 'GPL'),
        ('apache license', 'Apache-2.0'),
        ('redistribution and use in source and binary', 'BSD'),
        ('permission is hereby granted, free of charge', 'MIT'),
        ('permission to use, copy, modify, and/or distribute', 'ISC'),
        ("provided 'as-is', without any express or implied", 'Zlib'),
    ):
        if needle in u[:8000]:
            return name
    return 'UNKLAR'


found = collections.defaultdict(list)
for p in json.loads(cfg.read_text())['packages']:
    uri = p['rootUri']
    root = pathlib.Path(urllib.parse.unquote(uri[7:])) if uri.startswith('file://') else (cfg.parent / uri).resolve()
    lic = None
    for d in (root, root.parent, root.parent.parent):
        files = sorted(f for f in d.glob('*') if re.fullmatch(r'(LICENSE|LICENCE|COPYING)(\.\w+)?', f.name, re.I))
        if files:
            lic = files[0]
            break
    found[kind(lic.read_text(errors='replace')) if lic else 'KEINE'].append(p['name'])

print('LIZENZ-ZAEHLUNG', {k: len(v) for k, v in sorted(found.items())})
for k, v in sorted(found.items()):
    if k not in ('BSD', 'MIT', 'Apache-2.0'):
        print('LIZENZ', k, ' '.join(sorted(v)))
