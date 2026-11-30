#!/usr/bin/env python3
"""MBA_B3 - executa TODA a analise do zero, na ordem, gravando o log de cada etapa em docs/relatorios/mba/b3/logs/ e gerando o relatorio ao final.

  python tools/mba/mba_b3_run_all.py --root "<Common>/Files/MarketBehaviorAnalyzer_B3/<corretora>" --cache <pasta_temporaria> [--last-day 2026-10-19]

Os arquivos de origem (CSV do coletor) nunca sao alterados. Etapas (nome do log = nome da etapa):
  load, prep, slots_WINSN, slots_WDOSN, horizon_*, windows_*, profile_*, regime, struct_*, extra, streak_deepdive, streak_first, opening_check,
  wait_*, wait_placebo_*, wait_signflip, calendar, news, flow, verify_*, report.
"""
import argparse, os, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True, help="pasta da corretora dentro de MarketBehaviorAnalyzer_B3")
    ap.add_argument("--cache", required=True)
    ap.add_argument("--last-day", default="2026-10-19")
    ap.add_argument("--out", default=os.path.join(ROOT, "docs", "relatorios", "mba", "b3"))
    ap.add_argument("--report", default=os.path.join(ROOT, "docs", "relatorios", "RELATORIO-MBA-B3-WIN-WDO-2026-10-20.md"))
    a = ap.parse_args()
    logs = os.path.join(a.out, "logs")
    os.makedirs(logs, exist_ok=True)
    py = sys.executable
    t = lambda n: os.path.join(HERE, n)
    news = os.path.join(a.root, "WINZ26", "LIVE", "NEWS")
    steps = [("load", [t("mba_b3_load.py"), "--root", a.root, "--out", a.cache]),
             ("prep", [t("mba_b3_prep.py"), "--cache", a.cache, "--last-day", a.last_day])]
    for s in ("WINSN", "WDOSN"):
        steps += [(f"slots_{s}", [t("mba_b3_slots.py"), "--cache", a.cache, "--sym", s, "--out", os.path.join(a.out, "slots"), "--placebo", "20"]),
                  (f"horizon_{s}", [t("mba_b3_horizon.py"), "--cache", a.cache, "--sym", s, "--out", os.path.join(a.out, "slots"), "--placebo", "40"]),
                  (f"windows_{s}", [t("mba_b3_windows.py"), "--cache", a.cache, "--sym", s, "--out", os.path.join(a.out, "windows"), "--placebo", "40"]),
                  (f"profile_{s}", [t("mba_b3_profile.py"), "--cache", a.cache, "--sym", s, "--out", os.path.join(a.out, "profile")]),
                  (f"struct_{s}", [t("mba_b3_struct.py"), "--cache", a.cache, "--sym", s, "--out", os.path.join(a.out, "struct"), "--placebo", "60"]),
                  (f"nyclock_{s}", [t("mba_b3_nyclock.py"), "--cache", a.cache, "--sym", s, "--out", os.path.join(a.out, "nyclock"), "--placebo", "40"]),
                  (f"wait_{s}", [t("mba_b3_wait.py"), "--cache", a.cache, "--sym", s, "--out", os.path.join(a.out, "wait")]),
                  (f"wait_placebo_{s}", [t("mba_b3_wait.py"), "--cache", a.cache, "--sym", s, "--out", os.path.join(a.out, "wait"), "--placebo-shuffle", "20"])]
    steps += [("regime", [t("mba_b3_regime.py"), "--cache", a.cache, "--out", os.path.join(a.out, "regime")]),
              ("extra", [t("mba_b3_extra.py"), "--cache", a.cache, "--out", os.path.join(a.out, "extra")]),
              ("streak_deepdive", [t("mba_b3_streak_deepdive.py"), "--cache", a.cache, "--out", os.path.join(a.out, "extra")]),
              ("streak_first", [t("mba_b3_streak_first.py"), a.cache]),
              ("opening_check", [t("mba_b3_opening_check.py"), a.cache]),
              ("wait_signflip", [t("mba_b3_wait_signflip.py"), a.cache]),
              ("calendar", [t("mba_b3_calendar.py"), "--cache", a.cache, "--out", os.path.join(a.out, "calendar")]),
              ("news", [t("mba_b3_news.py"), "--cache", a.cache, "--news", news, "--out", os.path.join(a.out, "news")]),
              ("flow", [t("mba_b3_flow.py"), "--cache", a.cache, "--root", a.root, "--out", os.path.join(a.out, "flow")])]
    for s in ("WINSN", "WDOSN"):
        steps += [(f"verify_{s}", [t("mba_b3_verify.py"), "--root", a.root, "--cache", a.cache, "--sym", s, "--n", "400"]),
                  (f"verify_wait_{s}", [t("mba_b3_verify.py"), "--wait", "--root", a.root, "--cache", a.cache, "--sym", s, "--n", "150"])]
    for s_ in ("WINSN", "WDOSN"):
        steps += [(f"tabela_{s_}", [t("mba_b3_tabela.py"), "--cache", a.cache, "--sym", s_, "--out", os.path.join(a.out, "tabela"), "--placebo", "30"])]
        for g_ in ("1", "5", "15", "30", "60"):
            steps += [(f"espera_{s_}_g{g_}", [t("mba_b3_espera.py"), "--cache", a.cache, "--sym", s_, "--out", os.path.join(a.out, "espera"), "--grid", g_, "--placebo", "20"])]
        steps += [(f"cond_{s_}", [t("mba_b3_cond.py"), "--cache", a.cache, "--root", a.root, "--sym", s_, "--out", os.path.join(a.out, "cond"), "--tfs", "M5", "M15", "M30", "H1", "--placebo", "30"]),
                  (f"cond_m1_{s_}", [t("mba_b3_cond.py"), "--cache", a.cache, "--root", a.root, "--sym", s_, "--out", os.path.join(a.out, "cond_m1"), "--tfs", "M1", "--placebo", "6"])]
    steps += [("forward_freeze", [t("mba_b3_forward.py"), "freeze", "--b3", a.out, "--out", os.path.join(a.out, "forward", "candidatos_congelados_2026-10-20.csv")]),
              ("docx_WIN", [t("mba_b3_docx.py"), "--b3", a.out, "--sym", "WINSN", "--out", os.path.join(ROOT, "docs", "relatorios", "WIN-TABELA-COMPLETA-2026-10-20.docx")]),
              ("docx_WDO", [t("mba_b3_docx.py"), "--b3", a.out, "--sym", "WDOSN", "--out", os.path.join(ROOT, "docs", "relatorios", "WDO-TABELA-COMPLETA-2026-10-20.docx")])]
    steps += [("report", [t("mba_b3_report.py"), "--b3", a.out, "--out", a.report])]
    for name, cmd in steps:
        t0 = time.time()
        r = subprocess.run([py] + cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", cwd=ROOT)
        with open(os.path.join(logs, f"{name}.txt"), "w", encoding="utf-8") as f:
            f.write(r.stdout)
            if r.returncode:
                f.write("\n--- STDERR ---\n" + r.stderr)
        print(f"{name:22s} rc={r.returncode} {time.time() - t0:6.1f}s", flush=True)
        if r.returncode:
            print(r.stderr[-1500:])
            sys.exit(r.returncode)


if __name__ == "__main__":
    main()
