"""Noite 26-27/11: os 4 EAs no WINZ26_R (ticks reais), uma busca completa por EA, em sequencia."""
import lab, time
for tag, n, seed, tmo1, kw in [('phb', 3000, 21, 30, {}), ('sgw', 1200, 22, 35, dict(tmo2=15, tmo4=45)),
                               ('qfx', 1500, 23, 40, dict(tmo2=20, tmo4=45)), ('pam1', 2000, 24, 40, dict(tmo2=20, tmo4=45)),
                               ('pam5', 2000, 25, 40, dict(tmo2=20, tmo4=45))]:
    t0 = time.time(); print(f'===== {tag} =====', flush=True)
    try: lab.full(tag, n, seed, tmo1, **kw)
    except Exception as e: print('ERRO', tag, repr(e), flush=True)
    print(f'===== {tag} fim em {(time.time() - t0) / 60:.0f} min =====', time.strftime('%H:%M'), flush=True)
