import sys
import tempfile
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
import campaign_journal as j
import research_memory as m
class JournalTests(unittest.TestCase):
    def test_persist_reuse_and_missing(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d);ev=root/"evidence";ev.mkdir()
            p=ev/"baseline.htm";p.write_text("baseline")
            raw=ev/"test.xml";raw.write_text("result")
            out=root/"campaign"
            ctx={k:"verified" for k in m.FIELDS if k!="params"}
            ctx["backend"]="native"
            s={"database":str(root/"memory.sqlite"),"evidence_roots":[str(ev)],"contexts":{"w":ctx},"baseline_evidence":{"verified":True,"original_defaults":True,"campaign_output":str(out),"report":str(p),"sha256":m.digest(p),"source_hash":ctx["source_hash"]}}
            q=j.Journal(s,out,"native")
            q.record("w",{"a":1},"screen","COMPLETED",{"net":-1},raw)
            q.record("w",{"a":2},"screen","MISSING",reason="no row")
            self.assertEqual(q.reuse("w",{"a":1},"screen")["net"],-1)
            self.assertIsNone(q.reuse("w",{"a":2},"screen"))
            self.assertEqual(q.export(),{"COMPLETED":1,"MISSING":1,"REUSED":1})
            q.db.close()
if __name__=="__main__":unittest.main()
