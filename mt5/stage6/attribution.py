"""python attribution.py path/to/stage5-preset11.html"""
from check import read, number, D, sys, ROOT, require, BASE
import csv

f,p,d = read(sys.argv[1])
require(f['Expert:']=='MSS_Stage5_Tester' and f['Symbol:']=='EURUSD' and f['Period:']==BASE and
        p==next((ROOT/'presets').glob('11_*.set')).read_text().splitlines() and
        all(number(r[8])==0 for r in d), 'Expected original 11 report')
out = csv.writer(sys.stdout, lineterminator='\n')
out.writerow('exit_year,side,N,lots,net0,net6,PF6,net16'.split(','))
for year in ('','2024','2025','2026'):
    for side in ('buy','sell','both'):
        rows = [(number(a[5]),sum(map(number,a[8:11]+b[8:11]))) for a,b in zip(d[::2],d[1::2])
                if b[0].startswith(year) and side in (a[3],'both')]
        if not rows:
            continue
        lots = sum(v for v,x in rows)
        net = sum(x for v,x in rows)
        adj = [x-6*v for v,x in rows]
        loss = -sum(min(0,x) for x in adj)
        out.writerow([year or 'all',side,len(rows),lots,net,sum(adj),
                      round(sum(max(0,x) for x in adj)/loss,4) if loss else '', net-16*lots])
