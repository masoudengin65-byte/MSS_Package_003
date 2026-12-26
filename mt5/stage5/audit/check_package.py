"""Static package consistency tests; not an MQL compiler or trading simulation."""
import re,csv,hashlib
from pathlib import Path
root=Path(__file__).resolve().parents[1]
s=(root/'MSS_Stage5_Tester.mq5').read_text()
names=set(re.findall(r'^input\s+\w+\s+(\w+)=',s,re.M))
assert len(names)==19
presets=list((root/'presets').glob('*.set'))
assert len(presets)==12
for f in presets:
    d=dict(x.split('=',1) for x in f.read_text().splitlines())
    assert set(d)==names
    assert float(d['TargetRisk'])==1 and float(d['MaxRisk'])==5
assert s.count('{')==s.count('}') and s.count('(')==s.count(')')
assert s.count('MQLInfoInteger(MQL_TESTER)')==2
assert 'TargetRisk>1.0' in s and 'MaxRisk>5' in s and 'risk>MaxRisk' in s
assert 'riskHalt=true' in s
archive=root.parent/'stage4'/'MSS_Stage4_Tester.mq5'
assert hashlib.sha256(archive.read_bytes()).hexdigest()==(root/'audit/source_sha256.txt').read_text().split()[0]
with (root/'audit/summary.csv').open() as f: rows=list(csv.DictReader(f))
assert len(rows)==6 and sum(int(r['trades']) for r in rows)==2684
assert all(r['reconciled']=='True' and int(r['risk_gt5_count'])==0 for r in rows)
assert sum(int(r['risk_gt1_count']) for r in rows)==617
print('PASS: archive hash, aggregate report counts, 12 SET schemas, bounds and static source checks. MQL compile/real tick test NOT RUN.')
