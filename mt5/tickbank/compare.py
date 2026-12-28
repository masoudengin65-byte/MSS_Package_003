"""Estimate hourly server offsets using Alpari MSS_M15_V1 close quotes."""
import sys
import datetime as dt
from bank import Path, np, pq, ITEMS, save_csv

def compare(feed,archive,month):
    quotes={}
    mapping={}
    with open(feed,encoding='utf-8-sig') as f:
        for line in f:
            a=line.rstrip().split(';')
            if a[0]=='SPEC':
                mapping[a[1]]=a[2]
                quotes[a[2]]={}
            if a[0]=='BAR':
                tm=dt.datetime.strptime(a[2],'%Y.%m.%d %H:%M:%S').replace(tzinfo=dt.timezone.utc)
                quotes[mapping[a[1]]][int(tm.timestamp())//900]=float(a[6])
    results=[]
    for item in ITEMS:
        sym=item['symbol']
        if item['month']!=month or sym not in quotes: continue
        p=archive/sym/Path(item['path']).name
        tab=pq.ParquetFile(p).read(columns=['timestamp','bid'])
        b=tab['bid'].to_numpy()/item['scale']
        idx=tab['timestamp'].to_numpy().astype('datetime64[s]').astype('int64')//900
        last=np.r_[idx[:-1]!=idx[1:], True]
        idx,b=idx[last],b[last]
        for offset in range(-1,6):
            diff=np.array([abs(q-quotes[sym][k+offset*4]) for k,q in zip(idx,b) if k+offset*4 in quotes[sym]])
            if len(diff):
                results.append([month,sym,offset,len(diff),round(float(np.median(diff)),7),round(float(np.quantile(diff,.95)),7)])
    return results

if __name__=='__main__':
    rows=[['month','symbol','offset_hours','matched_M15','median_abs_close_diff','p95_abs_close_diff']]
    for m in sys.argv[3:]:
        rows+=compare(sys.argv[1],Path(sys.argv[2]),m)
    save_csv(Path('comparison.csv'),rows)
