#!/usr/bin/env python3
"""Unpack pinned, integrity-checked browser distributions; no npm install needed."""
import base64
import hashlib
from pathlib import Path
import tarfile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'Resources/Preview/vendor'
PACKAGES = {
    'marked': ('18.3.0', 'ed8zmPXlBb3UfGXN5iHMQyMhFpdqLgoV5umUXx/Q1R+FW3q8VpqpyoKUwlENL9appo2UMvNLURDVaT3AMOryGA==', {'package/lib/marked.umd.js': 'marked.umd.js', 'package/LICENSE': 'marked-LICENSE.md'}),
    'katex': ('0.19.1', 'jG8uKntjSEcm2EpQOh0XturpPuuC9r3Sq5HLHdsFdWZT27E672SF19QEi+of0/YeOy15lDgRhKvr5614uRrEfA==', {'package/dist/katex.min.js': 'katex.min.js', 'package/dist/katex.min.css': 'katex.min.css', 'package/LICENSE': 'katex-LICENSE.txt'}),
    'dompurify': ('3.5.0', 'LYC0ZkE8P1V42JsRYTwMdme/2ET8SpOc5AA2eOFjP/IadvRd2fwiT4TVz5vkfy0XUx12aS2UaRkTnfVPNOv9vw==', {'package/dist/purify.min.js': 'purify.min.js', 'package/LICENSE': 'dompurify-LICENSE.txt'}),
}
OUT.mkdir(parents=True, exist_ok=True)
for name, (version, integrity, mapping) in PACKAGES.items():
    archive = ROOT / f'build/dependencies/{name}.tgz'
    actual = base64.b64encode(hashlib.sha512(archive.read_bytes()).digest()).decode()
    if actual != integrity:
        raise SystemExit(f'Integrity mismatch: {name}')
    with tarfile.open(archive) as package:
        if name == 'katex':
            for member in package.getmembers():
                if member.isfile() and member.name.startswith('package/dist/fonts/'):
                    mapping[member.name] = 'fonts/' + Path(member.name).name
        for source, destination in mapping.items():
            target = OUT / destination
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(package.extractfile(source).read())
    print(f'{name} {version}: verified and bundled')
(OUT / 'versions.json').write_text(__import__('json').dumps({name: values[0] for name, values in PACKAGES.items()}, indent=2) + '\n')
