from pathlib import Path
r=Path(__file__).parent
p=r/'docs/assets/download-crosspoint.svg';s=p.read_text(encoding='utf-8').replace('Download Borges con Borges · Solo Xteink X4','Download Borges firmware for Xteink X4');new=p.with_name('download-firmware.svg');new.write_text(s,encoding='utf-8');p.unlink()
for p in [r/'README.md',*r.joinpath('docs').glob('*.md')]:
    s=p.read_text(encoding='utf-8').replace('download-crosspoint.svg','download-firmware.svg')
    s=s.replace('Conservá el nombre de la carpeta:','Usá el nombre borges.koplugin:')
    s=s.replace('permite actualizar instalaciones anteriores de Borges.','si actualizás una instalación anterior, renombrá primero su carpeta y conservá tus archivos de configuración.')
    p.write_text(s,encoding='utf-8')
(r/'borges.koplugin/README.md').write_text('# Borges for KOReader\n\n[Installation and downloads](https://github.com/totokatz/borges.koplugin#install-in-three-steps) · [Español](https://github.com/totokatz/borges.koplugin/blob/main/docs/README.es.md)\n\nCopy the `borges.koplugin` folder into `koreader/plugins/`, restart KOReader and open **Tools → Borges → Account**.\n\nFor an existing installation, close KOReader, rename its plugin folder to `borges.koplugin`, and copy the new files over it. Keep your local configuration and only one installed copy.\n',encoding='utf-8')
