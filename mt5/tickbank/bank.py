"""Public, anonymous monthly Parquet archive. No broker connection or account."""
import argparse, csv, hashlib, json, os, shutil, time, urllib.request
from pathlib import Path
import numpy as np
import pyarrow.parquet as pq

HERE = Path(__file__).resolve().parent
ITEMS = json.loads((HERE/'manifest.json').read_text())
SOURCES = {'EURUSD':'expected-value/dukascopy-ticks','XAUUSD':'Henrik404/dukascopy-ticks'}

def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f,'sha256').hexdigest()

def acquire(root, item, offline):
    sym = item['symbol']
    repo = SOURCES[sym]
    if item['repo'] != repo or '..' in item['path'] or not item['path'].endswith('.parquet'):
        raise ValueError('invalid manifest')
    p = root/sym/Path(item['path']).name
    p.parent.mkdir(parents=True,exist_ok=True)
    if p.exists():
        if digest(p) == item['sha256']:
            return p
        raise ValueError('Existing file failed SHA256. Move it aside before retrying.')
    if offline:
        raise FileNotFoundError(p)
    url = 'https://huggingface.co/datasets/'+repo+'/resolve/main/'+item['path']
    tmp = p.with_suffix('.partial')
    for attempt in range(3):
        try:
            with urllib.request.urlopen(url,timeout=100) as response, tmp.open('wb') as out:
                shutil.copyfileobj(response,out,1024*1024)
            if tmp.stat().st_size != item['size'] or digest(tmp)!=item['sha256']:
                raise ValueError('download size/hash mismatch')
            tmp.replace(p)
            return p
        except (OSError,ValueError) as err:
            if attempt==2 or getattr(err,'code',0) in (401,403,404,429):
                raise
            time.sleep(3*(attempt+1))

def analyze(p,item):
    table=pq.ParquetFile(p).read(columns=['timestamp','bid','ask'])
    if not len(table) or any(c.null_count for c in table.columns):
        raise ValueError('empty or null')
    stamp=table['timestamp'].to_numpy()
    ms=stamp.astype('datetime64[ms]')
    if np.any(ms!=stamp) or np.any(ms[1:]<ms[:-1]):
        raise ValueError('timestamps not ordered or not ms')
    if any(str(i)[:7]!=item['month'] for i in (ms[0],ms[-1])):
        raise ValueError('month mismatch')
    bid=table['bid'].to_numpy()/item['scale']
    ask=table['ask'].to_numpy()/item['scale']
    if not np.all(np.isfinite(bid)&np.isfinite(ask)&(bid>0)&(ask>=bid)):
        raise ValueError('invalid or crossed prices')
    t=ms.astype('int64')
    delta=np.diff(t)
    gap_idx=np.flatnonzero(delta>=3600000)
    gaps=[(str(ms[i]),str(ms[i+1]),int(delta[i])) for i in gap_idx]
    spread=ask-bid
    med,q99=np.quantile(spread,[.5,.99])
    row=[item['symbol'],item['month'],len(t),str(ms[0]),str(ms[-1]),
         int((delta==0).sum()),int((delta>=3600000).sum()),int(delta.max(initial=0)),
         round(float(med),7),round(float(q99),7),round(float(spread.max()),7),
         int((spread>max(med*10,q99)).sum()),int((t[1:]//60000!=t[:-1]//60000).sum()+1)]
    return row,gaps,t,bid,ask

def write_binary(out,t,bid,ask):
    # File header counts, then time in UTC milliseconds and both prices.
    # Quote-only MT5 stream. Preserve different prices at the same millisecond.
    same=(t[1:]==t[:-1]) & (bid[1:]==bid[:-1]) & (ask[1:]==ask[:-1])
    if same.any():
        keep=np.r_[True,~same]
        t,bid,ask=t[keep],bid[keep],ask[keep]
        print('Collapsed equal UTC-ms/Bid/Ask records:',int(same.sum()))
    n=len(t)
    with out.open('wb') as fh:
        fh.write(int(n).to_bytes(8,'little'))
        for i in range(0,n,200000):
            j=min(i+200000,n)
            rows=np.empty(j-i,dtype=[('ms','<i8'),('bid','<f8'),('ask','<f8')])
            rows['ms'],rows['bid'],rows['ask']=t[i:j],bid[i:j],ask[i:j]
            rows.tofile(fh)

def save_csv(p,rows):
    tmp=p.with_suffix('.tmp')
    with tmp.open('w',encoding='utf-8-sig',newline='') as f:
        csv.writer(f).writerows(rows)
    tmp.replace(p)

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--root',type=Path,default=HERE/'bank')
    parser.add_argument('--start',default='2025-01')
    parser.add_argument('--end',default='2025-01')
    parser.add_argument('--symbol',choices=['ALL',*SOURCES],default='ALL')
    parser.add_argument('--offline',action='store_true')
    parser.add_argument('--export',action='store_true')
    args=parser.parse_args()
    months={i['month'] for i in ITEMS}
    if args.start not in months or args.end not in months or args.start>args.end:
        parser.error('Choose YYYY-MM within 2020-09 .. 2026-01')
    root=args.root
    root.mkdir(exist_ok=True,parents=True)
    report=root/(args.symbol+'_'+args.start+'_'+args.end)
    report.mkdir(exist_ok=True)
    summary=[['symbol','month','ticks','first_utc','last_utc','same_ms','gaps_1h','max_gap_ms','median_spread','p99_spread','max_spread','wide_spreads','minutes_with_ticks']]
    gaps=[['symbol','before_utc','after_utc','gap_ms']]
    errors=[['symbol','month','reason']]
    last={}
    for item in ITEMS:
        sym,m=item['symbol'],item['month']
        if args.symbol not in ('ALL',sym) or not args.start<=m<=args.end: continue
        try:
            p=acquire(root,item,args.offline)
            row,holes,t,bid,ask=analyze(p,item)
            if args.export:
                out=report/(sym+'_'+m+'.bin')
                tmp=out.with_suffix('.tmp')
                write_binary(tmp,t,bid,ask)
                tmp.replace(out)
            if sym in last:
                before=np.datetime64(last[sym],'ms')
                diff=int(t[0])-int(before.astype('int64'))
                if diff>=3600000: gaps.append([sym,str(before),row[3],diff])
            last[sym]=row[4]
            summary.append(row)
            gaps.extend([[sym,*h] for h in holes])
            print(sym,m,'OK',row[2],flush=True)
            del t,bid,ask
        except Exception as err:
            print(sym,m,'ERROR',err,flush=True)
            errors.append([sym,m,str(err)])
            if getattr(err,'code',None)==429: break
    for name,rows in [('quality',summary),('gaps',gaps),('errors',errors)]:
        save_csv(report/(name+'.csv'),rows)
    if len(errors)>1: raise SystemExit('INCOMPLETE - check errors.csv')
    print('Checks complete. Review trading sessions and gaps before testing.')

if __name__=='__main__': main()
