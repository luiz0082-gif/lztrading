"""Fixtures determinísticas do cursor composto de ticks do VantagePulse VP109 (secao 5.3 e fase 2 da especificacao).

ATENCAO: isto testa o ALGORITMO (modelo em Python identico ao DrainTicks/IngestOne do .mq5), nao o EX5 compilado.
A fonte simula CopyTicks(from_msc, count): devolve registros com time_msc >= from_msc, em ordem, ate `count`.
Criterio: nenhum tick pode desaparecer nem duplicar em silencio."""
import sys

class Source:
    def __init__(self, recs): self.recs = list(recs)
    def append(self, recs): self.recs += recs
    def copy_ticks(self, from_ms, count):
        out = [r for r in self.recs if r[0] >= from_ms]
        return out[:count]

class Engine:
    """Replica do cursor: (g_cur_msc, g_edge = registros consumidos naquele ms)."""
    def __init__(self, src, batch=3, max_batches=5, start_ms=0):
        self.src, self.batch, self.max_batches = src, batch, max_batches
        self.cur_msc, self.edge = start_ms, []
        self.processed, self.dup_boundary, self.mismatch = [], 0, 0
        self.invalid, self.ooo, self.last_time, self.last_full = 0, 0, None, False
    def ingest(self, r):
        if r[0] == self.cur_msc: pass
        else: self.cur_msc, self.edge = r[0], []
        self.edge.append(r)
        bid, ask = r[2], r[3]
        if bid <= 0 or ask <= 0 or ask < bid: self.invalid += 1; return
        if self.last_time is not None and r[0] < self.last_time: self.ooo += 1; return
        self.last_time = r[0]; self.processed.append(r)
    def drain(self):
        total, self.last_full = 0, False
        for _ in range(self.max_batches):
            want = self.batch + len(self.edge) + 1
            ticks = self.src.copy_ticks(self.cur_msc, want)
            n = len(ticks)
            if n == 0: break
            i = skipped = 0
            while i < n and ticks[i][0] == self.cur_msc and skipped < len(self.edge):
                if ticks[i] != self.edge[skipped]: self.mismatch += 1; break
                skipped += 1; i += 1; self.dup_boundary += 1
            new = 0
            while i < n: self.ingest(ticks[i]); i += 1; new += 1
            total += new
            if n >= want: self.last_full = True
            else: self.last_full = False; break
        return total

def T(ms, bid=100.0, ask=100.5, last=0.0, flags=6, vol=0): return (ms, flags, bid, ask, last, vol)

def run_to_end(eng, max_rounds=1000):
    for _ in range(max_rounds):
        eng.drain()
        if not eng.last_full: break

def check(name, cond, extra=""):
    print(("OK   " if cond else "FALHA"), name, extra)
    if not cond: check.fail += 1
check.fail = 0

# 1. ordenados normalmente
src = Source([T(1000 + i) for i in range(10)])
e = Engine(src, batch=3, start_ms=1000); run_to_end(e)
check("1 ordenados: nenhum perdido/duplicado", e.processed == src.recs, f"{len(e.processed)}/10")

# 2. varios ticks no mesmo milissegundo (2, 5) com leitura em lotes de 3
for k in (2, 5, 8):
    recs = [T(1000)] + [T(1001, bid=100 + j * 0.5, ask=100.5 + j * 0.5) for j in range(k)] + [T(1002)]
    src = Source(recs)
    e = Engine(src, batch=3, start_ms=1000); run_to_end(e)
    check(f"2 {k} eventos no mesmo ms (conteudo distinto)", e.processed == recs, f"{len(e.processed)}/{len(recs)}")

# 3. registros IDENTICOS repetidos no mesmo ms: multiplicidade preservada
recs = [T(1000)] + [T(1001)] * 5 + [T(1002)] * 2
src = Source(recs)
e = Engine(src, batch=2, start_ms=1000); run_to_end(e)
check("3 identicos repetidos: multiplicidade preservada", e.processed == recs, f"{len(e.processed)}/{len(recs)}")

# 4. lote truncado: mais registros no mesmo ms que o tamanho do lote
recs = [T(2000, bid=100 + j * 0.5, ask=100.5 + j * 0.5) for j in range(11)]
src = Source(recs)
e = Engine(src, batch=3, start_ms=2000); run_to_end(e)
check("4 lote truncado no mesmo ms: avanca sem perder", e.processed == recs, f"{len(e.processed)}/11")

# 5. backlog maior que o limite por evento: continua no proximo evento
recs = [T(3000 + i) for i in range(50)]
src = Source(recs)
e = Engine(src, batch=4, max_batches=2, start_ms=3000)
n1 = e.drain()
check("5 backlog > limite por evento: sinaliza lote cheio", e.last_full and n1 < 50, f"{n1} no 1o evento")
run_to_end(e)
check("5 backlog: ao final nenhum perdido", e.processed == recs, f"{len(e.processed)}/50")

# 6. tick chega depois, no MESMO ms da fronteira ja consumida
src = Source([T(4000), T(4001), T(4001, bid=101, ask=101.5)])
e = Engine(src, batch=10, start_ms=4000); run_to_end(e)
src.append([T(4001, bid=102, ask=102.5), T(4002)])
run_to_end(e)
check("6 registro tardio no ms da fronteira entra uma unica vez", len(e.processed) == 5 and e.processed[-2] == T(4001, bid=102, ask=102.5), f"{len(e.processed)}/5 mismatch={e.mismatch}")

# 7. historico revisado na fronteira: detectado e contado (nao some em silencio)
src = Source([T(5000), T(5001, bid=100, ask=100.5)])
e = Engine(src, batch=10, start_ms=5000); run_to_end(e)
src.recs[1] = T(5001, bid=100.5, ask=101)   # revisao do registro ja consumido
run_to_end(e)
check("7 revisao na fronteira detectada", e.mismatch == 1, f"mismatch={e.mismatch}")

# 8. ticks invalidos e fora de ordem: contados, nunca em silencio
recs = [T(6000), T(6001, bid=0, ask=0), T(6002, bid=101, ask=100), T(6003), T(6002)]
src = Source(recs)
e = Engine(src, batch=10, start_ms=6000); run_to_end(e)
check("8 invalidos/fora de ordem contados", e.invalid == 2 and len(e.processed) == 2, f"invalidos={e.invalid} ooo={e.ooo} processados={len(e.processed)}")

# 9. troca de dia/sessao: salto grande de tempo entre ticks
recs = [T(7000), T(7001), T(86400000 + 7002), T(86400000 + 7003)]
src = Source(recs)
e = Engine(src, batch=2, start_ms=7000); run_to_end(e)
check("9 salto de sessao/dia", e.processed == recs, f"{len(e.processed)}/4")

# 10. varias rodadas curtas com chegada incremental
src = Source([])
e = Engine(src, batch=3, start_ms=8000)
all_recs = []
for k in range(6):
    new = [T(8000 + k * 2, bid=100 + k, ask=100.5 + k), T(8000 + k * 2, bid=100 + k, ask=100.5 + k)] if k % 2 == 0 else [T(8000 + k * 2)]
    src.append(new); all_recs += new
    run_to_end(e)
check("10 chegada incremental (com identicos)", e.processed == all_recs, f"{len(e.processed)}/{len(all_recs)}")

print("\nFALHAS:", check.fail)
sys.exit(1 if check.fail else 0)
