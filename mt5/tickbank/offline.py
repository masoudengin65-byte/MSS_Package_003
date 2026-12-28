"""Use the private annual quote archives. Never access a trading account."""
import argparse,calendar,os,zipfile,tempfile,shutil
from bank import HERE,ITEMS,digest,analyze,write_binary,Path,json

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--folder',type=Path,default=HERE)
    parser.add_argument('--start',default='2025-01')
    parser.add_argument('--end',default='2025-01')
    parser.add_argument('--symbol',choices=['ALL','EURUSD','XAUUSD'],default='ALL')
    parser.add_argument('--out',type=Path,default=HERE/'MSSBank')
    parser.add_argument('--supplement',action='store_true')
    args=parser.parse_args()
    if args.supplement:
        args.out=args.out/'Supplemented'
    months={i['month'] for i in ITEMS}
    if not (args.start in months and args.end in months and args.start<=args.end):
        parser.error('Invalid month range')
    known=json.loads((HERE/'annual.json').read_text())
    args.out.mkdir(parents=True,exist_ok=True)
    for yr in range(int(args.start[:4]),int(args.end[:4])+1):
        archive=args.folder/f'MSS_Ticks_{yr}.zip'
        if digest(archive)!=known[archive.name]:
            raise ValueError('Archive changed or incomplete: '+archive.name)
        with zipfile.ZipFile(archive) as z, tempfile.TemporaryDirectory() as work:
            for i in ITEMS:
                sym,m=i['symbol'],i['month']
                if args.symbol not in ('ALL',sym) or not m.startswith(str(yr)) or not args.start<=m<=args.end:
                    continue
                tag=sym+'_'+m
                p=Path(work)/'month.parquet'
                with z.open(tag+'.parquet') as src,p.open('wb') as dst:
                    shutil.copyfileobj(src,dst)
                row,_,t,b,a=analyze(p,dict(i,scale=1))
                if args.supplement and sym=='XAUUSD' and m in ('2025-10','2025-12'):
                    extra=HERE/'supplement'/(tag+'.parquet')
                    if digest(extra)!=json.loads((HERE/'supplement.json').read_text())[extra.name]:
                        raise ValueError('Supplement checksum mismatch')
                    _,_,st,sb,sa=analyze(extra,dict(i,scale=1))
                    import numpy as np
                    k=int(np.searchsorted(t,st[0]))
                    if k<len(t) and t[k]<=st[-1]:
                        raise ValueError('Supplement overlaps source')
                    t,b,a=[np.concatenate((v[:k],w,v[k:])) for v,w in [(t,st),(b,sb),(a,sa)]]
                    print('SECONDARY SOURCE',m,len(st))
                dest=args.out/(tag+'.bin')
                tmp=dest.with_suffix('.partial')
                if shutil.disk_usage(args.out).free < len(t)*24+10000000:
                    raise OSError('Not enough disk space for '+tag)
                write_binary(tmp,t,b,a)
                tmp.replace(dest)
                print(tag,len(t),'ticks verified',flush=True)
                del t,b,a
    print('Copy BIN files into MQL5/Files/MSSBank from:',args.out)
if __name__=='__main__':main()
