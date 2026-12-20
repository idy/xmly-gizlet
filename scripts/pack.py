"""Package an ARM64 executable for Runtime 1, and verify every archived file."""
from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
import json
import subprocess
import sys
import tomllib


def notices(target):
    cargo = subprocess.check_output([
        'cargo', 'metadata', '--locked', '--offline', '--format-version=1',
        '--features', 'gizlet-os', '--filter-platform', target,
    ])
    packages = json.loads(cargo)['packages']
    lines = []
    for dep in sorted(packages, key=lambda x: (x['name'], x['version'])):
        if dep['source'] is None:
            continue
        root = Path(dep['manifest_path']).parent
        lines += [f"{dep['name']} {dep['version']} ({dep['license'] or 'see license file'})",
                  dep.get('repository') or '', '']
        sources = [x for x in root.iterdir() if x.is_file() and
                   x.name.upper().startswith(('LICENSE', 'COPYING', 'NOTICE', 'COPYRIGHT'))]
        if dep['name'] == 'rayui':
            sources.extend((root / 'fonts').glob('*.txt'))
        for source in sorted(sources):
            lines += [source.read_text(encoding='utf-8', errors='replace').strip(), '']
    return '\n'.join(lines).encode('utf-8')


def main():
    spec = tomllib.loads(Path('gizlet.toml').read_text())
    package, = spec['packages']
    manifest = {k: spec[k] for k in ('id', 'name', 'names', 'version', 'runtime',
                                     'background', 'description', 'descriptions', 'color')}
    manifest.update(package, schema=1, icon='label.png')
    executable = Path(sys.argv[1]).read_bytes()
    if executable[:6] != b'\x7fELF\x02\x01' or int.from_bytes(executable[18:20], 'little') != 183:
        sys.exit('Expected a little-endian ARM64 ELF executable')
    for name in (b'libraylib.so.600', b'libgstreamer-1.0.so.0'):
        if name + b'\0' not in executable:
            sys.exit(f'Missing Runtime 1 dependency {name!r}')
    files = {
        'manifest.json': (json.dumps(manifest, ensure_ascii=False, indent=2) + '\n').encode(),
        'label.png': Path(spec['icon']).read_bytes(),
        'LICENSE': Path('LICENSE').read_bytes(),
        'NOTICES.txt': notices(package['target']),
        package['entry']: executable,
    }
    files['CHECKSUMS'] = ''.join(f'{sha256(data).hexdigest()}  {name}\n'
                                 for name, data in sorted(files.items())).encode()
    out = Path('dist') / '{id}-{version}-{target}-{tier}.gzl'.format(**manifest)
    out.parent.mkdir(exist_ok=True)
    with ZipFile(out, 'w') as archive:
        for name, data in sorted(files.items()):
            info = ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = (0o100755 if name == package['entry'] else 0o100644) << 16
            archive.writestr(info, data, compress_type=ZIP_DEFLATED, compresslevel=8)
    with ZipFile(out) as archive:
        if set(archive.namelist()) != files.keys() or any(archive.read(k) != v for k, v in files.items()):
            sys.exit('Package read-back mismatch')
        if not (archive.getinfo(package['entry']).external_attr >> 16) & 0o111:
            sys.exit('Non-executable entry')
    print(out, out.stat().st_size, sha256(out.read_bytes()).hexdigest())


if __name__ == '__main__':
    main()
