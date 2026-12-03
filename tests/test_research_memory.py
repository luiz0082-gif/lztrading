import sys
import tempfile
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
import research_memory as m
class MemoryTests(unittest.TestCase):
    def context(self):
        c={k:"verified" for k in m.FIELDS};c["params"]={"A":1,"B":False};return c
    def test_identity(self):
        c=self.context()
        self.assertEqual(m.identity(c),m.identity(dict(c,params={"B":False,"A":1})))
        self.assertNotEqual(m.identity(c),m.identity(dict(c,delay=12)))
        del c["history_id"]
        with self.assertRaises(ValueError):m.identity(c)
    def test_integrity(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"report.xml";p.write_text("original")
            db=m.connect(Path(d)/"memory.sqlite")
            try:
                c=self.context();m.store(db,c,{"status":"COMPLETED","profit":-10},p)
                self.assertEqual(m.lookup(db,c)["result"]["profit"],-10)
                p.write_text("changed");self.assertIsNone(m.lookup(db,c))
            finally:db.close()
    def test_csv(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"a.csv";p.write_text("a;b\n1;2\n3;4\n")
            self.assertEqual(m.inspect(p)["records"],2)
if __name__=="__main__":unittest.main()
