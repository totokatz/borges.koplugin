from pathlib import Path
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from fontTools.pens.svgPathPen import SVGPathPen
import re

r=Path(__file__).parent
font=instantiateVariableFont(TTFont(r/'Inter.ttf'), {'wght':550,'opsz':32})
glyphs=font.getGlyphSet(); cmap=font.getBestCmap(); scale=42/font['head'].unitsPerEm
x=64; paths=[]
for c in 'borges.':
    g=glyphs[cmap[ord(c)]]; pen=SVGPathPen(glyphs); g.draw(pen)
    paths.append(f'<path fill="{"#a9a9ad" if c=="." else "#f0f0ef"}" transform="translate({x:.3f},77) scale({scale},-{scale})" d="{pen.getCommands()}"/>')
    x += g.width*scale-42*.058
banner=r/'docs/assets/borges-banner.svg'
s=banner.read_text(encoding='utf-8')
s=re.sub(r'<text x="64" y="77".*?</text>', '\n'.join(paths),s)
s=s.replace('Lo que leés se queda con vos.','What you read stays with you.').replace('UNA VIDA ENTRE LÍNEAS','A LIFE BETWEEN THE LINES').replace('Lo que leés','What you read').replace('se queda <tspan fill="#86868b">con vos.</tspan>','stays <tspan fill="#86868b">with you.</tspan>').replace('Tu biblioteca, también en tu lector.','Your library, on your reader too.').replace('KOReader / CrossPoint','KOReader / Xteink X4')
banner.write_text(s,encoding='utf-8')
es=(r/'README.md').read_text(encoding='utf-8')
en=(r/'docs/README.en.md').read_text(encoding='utf-8')
en=en.replace('assets/','docs/assets/').replace('../highlightsdetoto.koplugin/','borges.koplugin/').replace('../README.md','docs/README.es.md').replace('(CROSSPOINT.md)','(docs/FIRMWARE.md)').replace('(RELEASING.md)','(docs/RELEASING.md)')
es=es.replace('src="docs/assets/','src="assets/').replace('(highlightsdetoto.koplugin/','(../borges.koplugin/').replace('(docs/CROSSPOINT.md)','(FIRMWARE.md)').replace('(docs/RELEASING.md)','(RELEASING.md)').replace('(docs/README.en.md)','(../README.md)')
for filename,text in [('README.md',en),('docs/README.es.md',es)]:
    text=text.replace('highlightsdetoto.koplugin','borges.koplugin')
    text=re.sub(r'https://github.com/runadev-arg/crosspoint-toto/releases/download/toto-v1.4.1-toto.1/firmware.bin','https://github.com/runadev-arg/borges-firmware/releases/latest/download/borges-x4.bin',text)
    text=re.sub(r'CrossPoint[^\n]*1\.4\.1[^\n]*\n','',text)
    text=text.replace('CrossPoint','Borges firmware').replace('Toto Sync','Borges')
    text=text.replace('1.4.1-toto.1','1.4.2-borges.2')
    (r/filename).write_text(text,encoding='utf-8')
(r/'docs/README.en.md').write_text('# Borges\n\n[Read the English installation guide](../README.md).\n',encoding='utf-8')
for p in (r/'docs/assets').glob('download*.svg'):
    s=p.read_text(encoding='utf-8').replace('Descargar Borges','Download Borges').replace('Descargar CrossPoint','Download Borges').replace('ZIP PARA KOREADER','KOREADER PLUGIN · ZIP').replace('CON BORGES · SOLO XTEINK X4','XTEINK X4 FIRMWARE · BIN')
    p.write_text(s,encoding='utf-8')

