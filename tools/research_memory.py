#!/usr/bin/env python3
"""Read-only evidence inventory and persistent exact-result index. Standard library."""
import argparse
import csv
import hashlib
import json
import math
import os
import sqlite3
from pathlib import Path

FIELDS=("source_hash","includes_hash","ex5_hash","backend","equivalence_id","broker","server","symbol","symbol_spec_hash","timeframe","from","to","history_id","tick_model","tester_build","deposit","currency","leverage","spread","delay","cost_model","session_rules","metrics_version","params")

def digest(path):
    h=hashlib.sha256()
    with open(path,"rb") as f:
        for chunk in iter(lambda:f.read(1024*1024),b""):h.update(chunk)
    return h.hexdigest()

def identity(context):
    if any(k not in context or context[k] is None or context[k]=="" for k in FIELDS):
        raise ValueError("Incomplete test identity")
    if not isinstance(context["params"],dict) or not context["params"]:
        raise ValueError("Full normalized effective parameter map required")
    return hashlib.sha256(json.dumps({k:context[k] for k in FIELDS},sort_keys=True,separators=(",",":"),allow_nan=False).encode()).hexdigest()

def connect(path):
    db=sqlite3.connect(path)
    db.execute("CREATE TABLE IF NOT EXISTS cases (id TEXT PRIMARY KEY, context TEXT NOT NULL, result TEXT NOT NULL, evidence TEXT NOT NULL, sha TEXT NOT NULL)")
    return db

def store(db,context,result,evidence):
    if result.get("status")!="COMPLETED":
        raise ValueError("Only complete results qualify for exact reuse; preserve failures in original ledger")
    p=Path(evidence).resolve()
    sha=digest(p)
    ident=identity(context)
    data=(ident,json.dumps(context,sort_keys=True),json.dumps(result,sort_keys=True,allow_nan=False),str(p),sha)
    with db:
        db.execute("INSERT OR IGNORE INTO cases VALUES (?,?,?,?,?)",data)
    return ident

def lookup(db,context):
    row=db.execute("SELECT result,evidence,sha FROM cases WHERE id=?",(identity(context),)).fetchone()
    if not row:return None
    result,path,sha=row
    try:
        if digest(path)!=sha:return None
    except OSError:return None
    return {"result":json.loads(result),"evidence":path,"sha256":sha}

def encoding(path):
    with open(path,"rb") as f: head=f.read(4)
    if head.startswith((b"\xff\xfe",b"\xfe\xff")):return "utf-16"
    return "utf-8-sig"

def inspect(path):
    out={"path":str(path),"bytes":path.stat().st_size,"sha256":digest(path)}
    suffix=path.suffix.lower()
    if suffix not in (".csv",".log",".set",".txt"):return out
    try:
        with path.open(encoding=encoding(path),newline="") as f:
            if suffix==".csv":
                sample=f.read(65536);f.seek(0)
                try: dialect=csv.Sniffer().sniff(sample,delimiters=",;\t")
                except csv.Error:dialect=csv.excel
                reader=csv.reader(f,dialect)
                header=next(reader,[])
                rows=bad=0
                for row in reader:
                    rows+=1
                    if len(row)!=len(header):bad+=1
                out.update(header=header,records=rows,width_mismatch=bad)
            elif suffix==".set":
                params={}
                for raw in f:
                    s=raw.strip()
                    if s and not s.startswith((";","#")) and "=" in s:
                        k,v=s.split("=",1);params[k.strip()]=v
                out["preset_parameters"]=params
            else:
                count=errors=0
                for raw in f:
                    count+=1
                    if any(x in raw.lower() for x in ("error","failed","rejected","erro","falha","reject")):errors+=1
                out.update(lines=count,error_keyword_lines=errors)
    except (UnicodeError,csv.Error,OSError) as e:out["read_error"]=str(e)
    return out

def inventory(roots):
    seen=set()
    for root in roots:
        root=Path(root).resolve()
        if not root.is_dir():yield {"path":str(root),"read_error":"Not a directory"};continue
        for folder,dirs,files in os.walk(root,followlinks=False):
            dirs[:]=[d for d in dirs if not (Path(folder)/d).is_symlink() and d not in (".git","__pycache__")]
            for name in files:
                p=Path(folder)/name
                if p.is_symlink() or p.suffix.lower() not in (".set",".csv",".log",".txt",".xml",".html",".htm",".json"):continue
                p=p.resolve()
                if p in seen:continue
                seen.add(p)
                try:yield inspect(p)
                except OSError as e:yield {"path":str(p),"read_error":str(e)}

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    sub=ap.add_subparsers(dest="action",required=True)
    p=sub.add_parser("inventory");p.add_argument("output",type=Path);p.add_argument("roots",nargs="+")
    p=sub.add_parser("store");p.add_argument("database");p.add_argument("context");p.add_argument("result");p.add_argument("evidence")
    p=sub.add_parser("lookup");p.add_argument("database");p.add_argument("context")
    a=ap.parse_args()
    if a.action=="inventory":
        # Never overwrite evidence. Output is a new JSONL file, outside the input directories.
        output=a.output.resolve()
        if any(output.is_relative_to(Path(r).resolve()) for r in a.roots):
            raise ValueError("Output must be outside scanned roots")
        with output.open("x",encoding="utf-8") as f:
            for record in inventory(a.roots):f.write(json.dumps(record,ensure_ascii=False)+"\n")
        return
    context=json.loads(Path(a.context).read_text(encoding="utf-8-sig"))
    db=connect(a.database)
    try:
        if a.action=="store":print(store(db,context,json.loads(Path(a.result).read_text(encoding="utf-8-sig")),a.evidence))
        else:print(json.dumps(lookup(db,context),ensure_ascii=False))
    finally:db.close()

if __name__=="__main__":main()
