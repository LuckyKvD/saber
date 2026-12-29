#!/usr/bin/env python3
"""Meldet bekannte Sicherheitslücken (OSV) und neuere Fassungen. Nur Information."""
import json, pathlib, re, subprocess, urllib.request


def osv(queries):
    body = json.dumps({'queries': [{'package': {'ecosystem': e, 'name': n}, 'version': v} for e, n, v in queries]}).encode()
    req = urllib.request.Request('https://api.osv.dev/v1/querybatch', body, {'Content-Type': 'application/json'})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)['results']


lock = pathlib.Path('pubspec.lock').read_text()
pub = []
for block in re.split(r'\n(?=  \S)', lock.split('\nsdks:')[0]):
    name = re.match(r'\s*(\w+):', block)
    version = re.search(r'\n    version: "([^"]+)"', block)
    if name and version and 'source: hosted' in block:
        pub.append(('Pub', name[1], version[1]))

gradle = pathlib.Path('android/app/build.gradle').read_text() if pathlib.Path('android/app/build.gradle').exists() else pathlib.Path('android/app/build.gradle.kts').read_text()
maven = [('Maven', f'{g}:{a}', v) for g, a, v in re.findall(r'implementation\(?\s*["\']([\w.\-]+):([\w.\-]+):([\w.\-]+)["\']', gradle)]

queries = pub + maven
for (eco, name, version), res in zip(queries, osv(queries)):
    for v in res.get('vulns', []):
        print(f'LUECKE {eco} {name} {version} {v["id"]}')
print(f'{len(pub)} Pub- und {len(maven)} Maven-Pakete geprüft.')

for _, name, version in maven:
    g, a = name.split(':')
    for base in ('https://dl.google.com/dl/android/maven2', 'https://repo1.maven.org/maven2'):
        try:
            with urllib.request.urlopen(f'{base}/{g.replace(".", "/")}/{a}/maven-metadata.xml', timeout=30) as r:
                xml = r.read().decode()
        except OSError:
            continue
        stable = [x for x in re.findall(r'<version>([^<]+)</version>', xml) if re.fullmatch(r'[\d.]+', x)]
        newest = max(stable, key=lambda s: [int(p) for p in s.split('.')], default=version)
        if newest != version:
            print(f'NEU Maven {name} {version} -> {newest}')
        break

out = subprocess.run(['flutter', 'pub', 'outdated', '--json'], capture_output=True, text=True).stdout
for p in json.loads(out[out.index('{'):])['packages']:
    get = lambda k: (p.get(k) or {}).get('version')
    cur, up, new = get('current'), get('upgradable'), get('latest')
    if p.get('kind') != 'transitive' and cur and new and cur != new:
        print(f'NEU Pub {p["package"]} {cur} -> moeglich {up}, neueste {new}')
    if p.get('isCurrentAffectedByAdvisory'):
        print(f'HINWEIS Pub {p["package"]} {cur}: Sicherheitsmeldung bei pub.dev')
