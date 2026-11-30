import os,glob
d=os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\010E047102812FC0C18890992854220E')
for p in (d+r'\logs\20261125.log', d+r'\Tester\logs\20261125.log'):
    if os.path.exists(p):
        print('==',p[-25:]); print('\n'.join(x[:170] for x in open(p,encoding='utf-16',errors='ignore').read().split('\n')[-22:]))
