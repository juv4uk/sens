#!/usr/bin/env python3
"""Fail-closed subset equivalence regression tests."""
import subprocess,sys,tempfile,unittest
from pathlib import Path
SCRIPT=Path(__file__).resolve().parents[2] / "scripts" / "validate-subset-equivalence.py"
A,B="a"*64,"b"*64
class Tests(unittest.TestCase):
 def setUp(self):
  self.t=tempfile.TemporaryDirectory(); self.addCleanup(self.t.cleanup); self.root=Path(self.t.name)
  self.paths=["a.lisp","b with spaces.lisp"]; self.corpus=self.root/"c.nul"
  self.corpus.write_bytes(b"\0".join(x.encode() for x in self.paths)+b"\0"); self.full=self.root/"full"; self.sub=self.root/"sub"
 def runner(self,path,rows,code=0,extra="",nl=True):
  end="\n" if nl else ""
  src=f'''#!/usr/bin/env python3
import sys
r={rows!r}
for p in sys.argv[1:]:
 if p in r: print(r[p]+'\\t'+p,end={end!r})
sys.stdout.write({extra!r})
sys.exit({code})
'''
  path.write_text(src); path.chmod(0o755)
 def invoke(self): return subprocess.run([sys.executable,str(SCRIPT),"2,3",str(self.corpus),str(self.full),str(self.sub)],capture_output=True,text=True)
 def good(self):
  self.runner(self.full,{self.paths[0]:A,self.paths[1]:B}); self.runner(self.sub,{self.paths[0]:A,self.paths[1]:"ERROR:MissingDomainWord"})
 def test_pass_requires_overlap_and_negative_control(self):
  self.good(); r=self.invoke(); self.assertEqual(r.returncode,0,r.stderr); self.assertIn("negative_control=1",r.stdout)
 def test_nonzero_or_partial_runner_fails_closed(self):
  self.runner(self.full,{self.paths[0]:A},7); self.runner(self.sub,{self.paths[0]:A}); r=self.invoke(); self.assertEqual(r.returncode,2); self.assertIn("exit=7",r.stderr)
 def test_missing_duplicate_extra_and_truncated_records_fail(self):
  cases=[({self.paths[0]:A},"incomplete output","",True),({self.paths[0]:A,self.paths[1]:"ERROR:MissingDomainWord"},"duplicate output path",f"{A}\t{self.paths[0]}\n",True),({self.paths[0]:A,self.paths[1]:"ERROR:MissingDomainWord"},"unexpected or duplicate", "ERROR:MissingDomainWord\tother.lisp\n",True),({self.paths[0]:A,self.paths[1]:"ERROR:MissingDomainWord"},"truncated output","",False)]
  for rows,needle,extra,nl in cases:
   with self.subTest(needle=needle):
    self.good(); self.runner(self.sub,rows,extra=extra,nl=nl); r=self.invoke(); self.assertEqual(r.returncode,2); self.assertIn(needle,r.stderr)
 def test_hash_mismatch_and_subset_only_acceptance_fail(self):
  self.runner(self.full,{self.paths[0]:A,self.paths[1]:B}); self.runner(self.sub,{self.paths[0]:B,self.paths[1]:"ERROR:MissingDomainWord"}); r=self.invoke(); self.assertEqual(r.returncode,1); self.assertIn("MISMATCH",r.stderr)
  self.runner(self.full,{self.paths[0]:A,self.paths[1]:"ERROR:MissingDomainWord"}); self.runner(self.sub,{self.paths[0]:A,self.paths[1]:B}); r=self.invoke(); self.assertEqual(r.returncode,1); self.assertIn("MISMATCH",r.stderr)
 def test_no_negative_control_and_duplicate_corpus_fail(self):
  self.runner(self.full,{self.paths[0]:A,self.paths[1]:B}); self.runner(self.sub,{self.paths[0]:A,self.paths[1]:B}); r=self.invoke(); self.assertEqual(r.returncode,2)
  self.corpus.write_bytes((self.paths[0]+"\0"+self.paths[0]+"\0").encode()); r=self.invoke(); self.assertEqual(r.returncode,2)
if __name__=="__main__": unittest.main()
