from pathlib import Path
import re,shutil
r=Path(__file__).parent
p=r/'docs/README.es.md';s=p.read_text(encoding='utf-8').replace('En \n','').replace('Borges firmware con Borges','Borges').replace('Borges firmware','Borges').replace('href="docs/README.en.md"','href="../README.md"');p.write_text(s,encoding='utf-8')
for root in [r/'borges.koplugin', r.parent/'.task-borges-web/borges.koplugin']:
    p=root/'RELEASE_NOTES.md'; s=p.read_text(encoding='utf-8')
    s=s.replace('## 2026.09.20.3', '## 2026.09.20.4\n\n- The installation folder is now borges.koplugin. Close KOReader and rename the existing plugin folder before copying this package over it. Keep your configuration files and only one installed copy.\n- The plugin appears as Borges and preserves existing account settings and offline synchronization data.\n\n## 2026.09.20.3',1)
    p.write_text(s,encoding='utf-8',newline='\n')
# Report invalid relative Markdown links before publishing.
for p in [r/'README.md',*r.joinpath('docs').glob('*.md')]:
    for link in re.findall(r'\]\(([^)]+)\)',p.read_text(encoding='utf-8')):
        if '://' not in link and not link.startswith('#'):
            if not (p.parent/link.split('#')[0]).exists(): print('MISSING',p.name,link)
