import sys, json, os, time, importlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ic, parse
q = importlib.import_module(sys.argv[1])
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), sys.argv[1] + '.jsonl')
done = set()
if os.path.exists(out):
    for l in open(out): done.add(json.loads(l)['tag'])
ic.close_terminal()
try:
    for tag, a, b, over in q.QUEUE:
        if tag in done: continue
        for _ in range(3):
            ic.kill_all()
            rep, secs = ic.run('VPX_' + str(os.getpid()), a, b, over, timeout=2400, keep=os.path.join(os.path.dirname(ic.__file__), 'last.htm'))
            if rep: break
        r = parse.parse(os.path.join(os.path.dirname(ic.__file__), 'last.htm')) if rep else None
        rec = dict(tag=tag, a=a, b=b, over=over, secs=round(secs), res=r)
        open(out, 'a').write(json.dumps(rec) + '\n')
        print(tag, a, b, over, '|', parse.fmt(r), '|', round(secs), 's', flush=True)
finally:
    ic.reopen()
    print('FIM', flush=True)
