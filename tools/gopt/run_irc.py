"""Fila IRC_HFT (29/11 09:30 -> 14:30): IRC_HFT_WIN no WINZ26_R e IRC_HFT_WDO no WDO$N_Q, copia isolada C:\\Clear_GOPT.
Espera a fila WDO terminar (ou 09:30). Sanidade antes (mesma config 2x = identico). Cada EA em subprocesso (simbolo diferente).
Log: tools/gopt/r3.log"""
import os, sys, time, subprocess
H = os.path.dirname(os.path.abspath(__file__))
LOG = os.path.join(H, 'r3.log')
START = time.mktime(time.strptime('2026-11-29 09:30', '%Y-%m-%d %H:%M'))
END = time.mktime(time.strptime('2026-11-29 14:30', '%Y-%m-%d %H:%M'))
JOBS = [('ircw', 'WINZ26_R', '0.5'), ('ircd', 'WDO$N_Q', '1.2')]


def log(m): open(LOG, 'a', encoding='utf-8').write(time.strftime('%d/%m %H:%M:%S ') + m + '\n')


def queue_busy():   # a fila WDO ainda roda?
    out = subprocess.run(['powershell', '-NoProfile', '-Command',
                          "Get-CimInstance Win32_Process -Filter \"Name='python.exe'\" | ?{$_.CommandLine -like '*run_wdo.py*'} | measure | select -Expand Count"],
                         capture_output=True, text=True).stdout.strip()
    return out not in ('', '0')


if __name__ == '__main__':
    while time.time() < START and queue_busy(): time.sleep(30)
    if queue_busy():   # passou das 09:30: para a fila WDO (o usuario marcou o IRC para 09:30)
        log('--- 09:30: fila WDO encerrada para comecar o IRC ---')
        subprocess.run(['powershell', '-NoProfile', '-Command',
                        "Get-CimInstance Win32_Process -Filter \"Name='python.exe'\" | ?{$_.CommandLine -like '*run_wdo.py*' -or $_.CommandLine -like '*sweep.py*'} | %{Stop-Process -Id $_.ProcessId -Force};"
                        "Get-Process terminal64,metatester64 -EA SilentlyContinue | ?{$_.Path -like 'C:\\Clear_GOPT\\*'} | Stop-Process -Force"])
        time.sleep(5)
    log('--- FILA IRC: inicio (IRC_HFT_WIN no WINZ26_R, IRC_HFT_WDO no WDO$N_Q) ---')
    for i, (tag, sym, cost) in enumerate(JOBS):
        left = (END - time.time()) / 60
        if left < 30: log(f'[{tag}] PRAZO: nao iniciado'); continue
        mins = (left - 20 * (len(JOBS) - i)) / (len(JOBS) - i)
        env = dict(os.environ, LAB_TERM='clq', LAB_SYM=sym, LAB_COST=cost, GOPT_DELAY='100')
        for k in ('LAB_FX', 'GOPT_ENV', 'LAB_DEPOSIT'): env.pop(k, None)
        r = subprocess.run([sys.executable, 'sanity.py', tag, '-', '0', '40'], cwd=H, capture_output=True, text=True, env=env)
        ok = 'IDENTICO' in r.stdout
        last = [l for l in r.stdout.strip().split('\n') if l.startswith('{')][-1:] or [r.stdout[-300:] + r.stderr[-300:]]
        log(f'[{tag}] SANIDADE: {"IDENTICO" if ok else "FALHOU"} {last[0][:300]}')
        if not ok: continue
        subprocess.run([sys.executable, 'sweep.py', tag, f'{mins:.0f}'], cwd=H, env=env)
    log('FILA IRC TERMINADA')
