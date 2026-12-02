"""Regenera, dentro do .mq5 do VantagePulse VP109, o corpo de InputsManifest() a partir das linhas `input ...`.
Uso: python tools/vp109/gen_manifest.py MQL5/Experts/VantagePulse_B3/VantagePulse_B3_VP109.mq5
Garante que o manifesto lista TODOS os parametros (nenhum herdado implicitamente)."""
import re, sys
p = sys.argv[1]
raw = open(p, 'rb').read()
crlf = b'\r\n' in raw
s = raw.decode('utf-8').replace('\r\n', '\n')
names = re.findall(r'^input\s+(?:[A-Za-z_][A-Za-z0-9_]*)\s+(Inp[A-Za-z0-9_]+)\s*=', s, re.M)
lines = []
for n in names:
    lines.append('   m += "%s=" + (string)%s + ";";' % (n, n))
body = '\n'.join(lines)
a, b = '//@@MANIFEST_BEGIN@@', '//@@MANIFEST_END@@'
i, j = s.index(a) + len(a), s.index(b)
s = s[:i] + '\n' + body + '\n' + s[j:]
out = s.replace('\n', '\r\n') if crlf else s
open(p, 'wb').write(out.encode('utf-8'))
print('inputs no manifesto:', len(names))
