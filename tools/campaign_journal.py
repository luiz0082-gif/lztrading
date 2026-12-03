"""Persistent test ledger, exact reuse and immutable evidence per campaign."""
from __future__ import annotations
import csv
import hashlib
import json
import sqlite3
import time
import uuid
from pathlib import Path
import research_memory as rm

def dump(x):
    return json.dumps(x,ensure_ascii=False,sort_keys=True,allow_nan=False,default=str)

def read(p):
    return json.loads(Path(p).read_text(encoding="utf-8-sig"))

class Journal:
    def __init__(self, settings, output, backend):
        self.s=settings
        self.out=Path(output).resolve()
        self.out.mkdir(parents=True,exist_ok=True)
        self.backend=backend
        self.db=rm.connect(Path(settings["database"]).resolve())
        self.db.execute("CREATE TABLE IF NOT EXISTS attempts (id TEXT PRIMARY KEY, campaign TEXT, window TEXT, status TEXT, record TEXT)")
        self.db.commit()
        self.campaign=str(self.out)
        # A human/local verifier must establish effective default inputs, not just absence of SET.
        baseline=settings["baseline_evidence"]
        if baseline.get("verified") is not True or baseline.get("original_defaults") is not True:
            raise ValueError("Original EA/default baseline not verified")
        if baseline.get("campaign_output")!=self.campaign:
            raise ValueError("Baseline evidence must refer to this campaign")
        bp=Path(baseline["report"]).resolve()
        if rm.digest(bp)!=baseline["sha256"]:
            raise ValueError("Baseline evidence hash mismatch")
        self.contexts=settings["contexts"]
        for wid,ctx in self.contexts.items():
            if ctx.get("backend")!=backend:
                raise ValueError("Wrong backend identity: "+wid)
            if ctx.get("source_hash")!=baseline["source_hash"]:
                raise ValueError("Baseline source mismatch")
            rm.identity(dict(ctx,params={"__schema_check__":1}))
        if not self.contexts:
            raise ValueError("Missing verified window identities")
        # Scoped scan; output and DB must not be part of input roots.
        roots=[Path(r).resolve() for r in settings["evidence_roots"]]
        if not roots or any(self.out.is_relative_to(r) or Path(settings["database"]).resolve().is_relative_to(r) for r in roots):
            raise ValueError("Provide scoped evidence roots outside output/database")
        inventory=self.out/"evidence_inventory.jsonl"
        if not inventory.exists():
            temp=inventory.with_suffix(".tmp")
            with temp.open("w",encoding="utf-8") as f:
                for r in rm.inventory(roots):
                    f.write(dump(r)+"\n")
            temp.replace(inventory)
        self.baseline=baseline
        (self.out/"baseline_evidence.json").write_text(dump(baseline),encoding="utf-8")
        self.hashes={}
    def context(self,window,params):
        c=dict(self.contexts[str(window)],params=params)
        rm.identity(c)
        return c
    def record(self,window,params,stage,status,metrics=None,evidence=None,reason=None):
        ctx=self.context(window,params)
        record={"campaign":self.campaign,"timestamp":time.time(),"window":str(window),
                "backend":self.backend,"stage":stage,"status":status,"context":ctx,
                "case_id":rm.identity(ctx),"metrics":metrics,"evidence":str(evidence) if evidence else None,
                "reason":reason,"cost_status":"RECONCILIATION_REQUIRED"}
        if evidence:
            p=Path(evidence).resolve()
            record["evidence"]=str(p)
            record["evidence_sha256"]=self.filehash(p)
        with self.db:
            self.db.execute("INSERT INTO attempts VALUES (?,?,?,?,?)",(uuid.uuid4().hex,self.campaign,str(window),status,dump(record)))
            if status=="COMPLETED" and evidence:
                # Same transaction as attempt; archive must remain immutable.
                self.db.execute("INSERT OR IGNORE INTO cases VALUES (?,?,?,?,?)",
                    (record["case_id"],dump(ctx),dump({"status":"COMPLETED","metrics":metrics}),record["evidence"],record["evidence_sha256"]))
        return record
    def filehash(self,p):
        p=Path(p).resolve()
        s=p.stat()
        k=(str(p),s.st_size,s.st_mtime_ns)
        if k not in self.hashes:self.hashes[k]=rm.digest(p)
        return self.hashes[k]
    def reuse(self,window,params,stage):
        ctx=self.context(window,params)
        r=self.db.execute("SELECT result,evidence,sha FROM cases WHERE id=?",(rm.identity(ctx),)).fetchone()
        if not r:return None
        result,p,sha=r
        try:
            if self.filehash(p)!=sha:return None
        except OSError:return None
        result=json.loads(result)
        if result.get("status")!="COMPLETED" or not isinstance(result.get("metrics"),dict):return None
        self.record(window,params,stage,"REUSED",result["metrics"],p)
        return result["metrics"]
    def historical_seeds(self,baseline,axes,limit=32):
        # Related but nonidentical context can inform candidate generation only.
        source=next(iter(self.contexts.values()))["source_hash"]
        candidates={}
        for ctx,res in self.db.execute("SELECT context,result FROM cases"):
            c=json.loads(ctx);r=json.loads(res).get("metrics",{})
            if c.get("source_hash")!=source or not isinstance(r,dict):continue
            p=c.get("params",{})
            if set(p)!=set(baseline) or any(p[k]!=v for k,v in baseline.items() if k not in axes):continue
            if any(p[k] not in vs for k,vs in axes.items()):continue
            try: score=float(r.get("net",r.get("profit",0)))
            except (TypeError,ValueError):continue
            if score>0:
                k=dump(p);candidates[k]=max(score,candidates.get(k,float("-inf")))
        return [json.loads(k) for k in sorted(candidates,key=candidates.get,reverse=True)[:limit]]
    def export(self):
        rows=self.db.execute("SELECT record FROM attempts WHERE campaign=? ORDER BY rowid",(self.campaign,))
        counts={}
        jp=self.out/"all_tests.jsonl"
        cp=self.out/"all_tests.csv"
        with jp.open("w",encoding="utf-8") as jf,cp.open("w",encoding="utf-8",newline="") as cf:
            fields=["case_id","window","backend","stage","status","cost_status","context","metrics","evidence","evidence_sha256","reason"]
            wr=csv.DictWriter(cf,fieldnames=fields);wr.writeheader()
            for (raw,) in rows:
                r=json.loads(raw);jf.write(raw+"\n")
                counts[r["status"]]=counts.get(r["status"],0)+1
                wr.writerow({k:dump(r[k]) if k in ("context","metrics") else r.get(k,"") for k in fields})
        lines=["# Campaign evidence ledger","",f"Campaign: {self.campaign}",f"Backend: {self.backend}","",
               "Counts are ledger events, not unique completed cases.",""]
        lines += [f"- {k}: {v}" for k,v in sorted(counts.items())]
        lines += ["","Every test event, including missing/failed/reused: all_tests.jsonl and all_tests.csv.",
                  "Raw metrics are preserved; optimization summaries do not contain individual deals.",
                  "Individual HTML reports and deal-level CSV are required for original baseline/finalists.",
                  "Costs must be independently reconciled; no automatic approval.",
                  "Inventory and baseline evidence: evidence_inventory.jsonl, baseline_evidence.json."]
        (self.out/"test_report.md").write_text("\n".join(lines)+"\n",encoding="utf-8")
        return counts
