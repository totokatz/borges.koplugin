from pathlib import Path
import re

root = Path(__file__).parent
old = root / 'highlightsdetoto.koplugin'
new = root / 'borges.koplugin'
if old.exists():
    old.rename(new)
for path in [*root.glob('scripts/*.py'), root / '.github/workflows/release.yml']:
    text = path.read_text(encoding='utf-8').replace('highlightsdetoto.koplugin', 'borges.koplugin')
    path.write_text(text, encoding='utf-8', newline='\n')
for name in ['main.lua', '_meta.lua']:
    path = new / name
    text = path.read_text(encoding='utf-8').replace('/plugins/highlightsdetoto.koplugin', '/plugins/borges.koplugin')
    text = text.replace('name = "highlightsdetoto"', 'name = "borges"').replace('Borges Sync', 'Borges')
    if name == '_meta.lua':
        text = re.sub(r'    -- `name`.*?    name =', '    name =', text, flags=re.S)
    path.write_text(text, encoding='utf-8', newline='\n')
(new / 'plugin_version.lua').write_text('return "2026.09.20.3"\n', encoding='utf-8')

