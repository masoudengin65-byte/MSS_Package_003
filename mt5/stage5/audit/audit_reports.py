"""Reproduce aggregate audit of MT5 XLSX reports. Usage: python audit_reports.py INPUT_DIR OUTPUT_DIR.
Inputs stay private. Requires openpyxl. No account IDs, tickets or trade-level timestamps emitted."""
import csv, sys, statistics
from pathlib import Path
from datetime import datetime
from collections import defaultdict
import openpyxl

def metrics(ts):
    p=[t['net'] for t in ts]; pos=sum(x for x in p if x>0); neg=-sum(x for x in p if x<0)
    return dict(trades=len(p), net_usd=round(sum(p),2), wins=sum(x>0 for x in p), win_pct=round(100*sum(x>0 for x in p)/len(p),2),pf=round(pos/neg,4) if neg else '',avg_usd=round(statistics.mean(p),2), risk_min_pct=round(min(t['risk'] for t in ts),4),risk_max_pct=round(max(t['risk'] for t in ts),4),risk_gt1_count=sum(t['risk']>1.00001 for t in ts),risk_gt5_count=sum(t['risk']>5.00001 for t in ts),max_realized_loss_pct=round(max(0,max(-t['net']/t['balance']*100 for t in ts)),4),swap_usd=round(sum(t['swap'] for t in ts),2),commission_usd=round(sum(t['commission'] for t in ts),2),avg_R=round(statistics.mean(t['net']/t['risk_usd'] for t in ts),4),median_hours=round(statistics.median(t['hours'] for t in ts),2))
def audit(path):
    rows=list(openpyxl.load_workbook(path,read_only=True,data_only=True).active.values)
    h={r[0].rstrip(':'):r[3] for r in rows[:67] if isinstance(r[0],str)}
    settings=dict(r[3].split('=',1) for r in rows[6:18])
    sym=h['Symbol']; mode=int(settings['Mode']); contract={'EURUSD':100000,'XAUUSD':100,'BITCOIN':1,'ETHEREUM':5}[sym]
    key=f'{sym}_M{mode}'
    o=next(i for i,r in enumerate(rows) if r[0]=='Orders'); d=next(i for i,r in enumerate(rows) if r[0]=='Deals')
    orders={r[1]:r for r in rows[o+2:d] if isinstance(r[1],(int,float))}
    ts=[]; pending=None; balance=float(h['Initial Deposit']); errors=[]; max_price_error=0.; deals=0
    for r in rows[d+2:]:
        if not isinstance(r[1],(int,float)): continue
        if r[3]=='balance':
            assert abs(float(r[10])-balance)<.01 and pending is None
            continue
        deals+=1; fees=sum(float(r[j] or 0) for j in (8,9,10))
        if abs(balance+fees-float(r[11]))>.011: errors.append('balance reconciliation')
        if r[4]=='in':
            assert pending is None and r[7] in orders
            order=orders[r[7]]; assert order[2]==sym and order[3]==r[3]
            direction=1 if r[3]=='buy' else -1
            sl=float(order[7]); tp=float(order[8]); fill=float(r[6]); vol=float(r[5]); risk_usd=direction*(fill-sl)*vol*contract
            assert risk_usd>0 and direction*(tp-fill)>0
            pending=dict(direction=r[3],entry=datetime.strptime(r[0],'%Y.%m.%d %H:%M:%S'),fill=fill,vol=vol,sign=direction,balance=balance,risk_usd=risk_usd,risk=100*risk_usd/balance,net=fees,swap=float(r[9]),commission=float(r[8]))
        elif r[4]=='out':
            assert pending is not None and r[3]!=pending['direction'] and abs(float(r[5])-pending['vol'])<1e-8 and r[7] in orders
            t=pending; t['exit']=datetime.strptime(r[0],'%Y.%m.%d %H:%M:%S'); t['hours']=(t['exit']-t['entry']).total_seconds()/3600
            t['net']+=fees;t['swap']+=float(r[9]);t['commission']+=float(r[8]);t['reason']=str(r[12]).split(' ')[0]
            max_price_error=max(max_price_error,abs(t['sign']*(float(r[6])-t['fill'])*t['vol']*contract-float(r[10])))
            ts.append(t);pending=None
        else: raise ValueError(f'Unsupported direction {r[4]}')
        balance=float(r[11])
    assert pending is None and not errors and len(ts)==int(h['Total Trades']) and deals==int(h['Total Deals'])
    assert abs(sum(t['net'] for t in ts)-float(h['Total Net Profit']))<.011
    assert abs(balance-float(h['Initial Deposit'])-float(h['Total Net Profit']))<.011
    assert max_price_error<.011, (sym,max_price_error)
    summary=dict(run=key,symbol=sym,mode=mode,period=h['Period'],quality=h['History Quality'],ticks=int(rows[24][7]),deposit_usd=h['Initial Deposit'],leverage=h['Leverage'],london=settings['LondonOnly'],atr_buffer=settings['ATRBuffer'],target_risk=settings['TargetRisk'],max_risk=settings['MaxRisk'],reward_risk=settings['RewardRisk'],contract_estimate=contract,report_pf=h['Profit Factor'],equity_dd_pct=float(rows[27][11].split('%')[0]),report_net_usd=h['Total Net Profit'],balance_end=balance,price_pnl_max_error=round(max_price_error,6),reconciled=True,**metrics(ts))
    groups=[]
    for group,func in [('direction',lambda t:t['direction']),('exit_year',lambda t:t['exit'].year),('entry_hour',lambda t:f"{t['entry'].hour:02d}"),('entry_session_4h',lambda t:f"{t['entry'].hour//4*4:02d}-{t['entry'].hour//4*4+4:02d}"),('entry_year_session_4h',lambda t:f"{t['entry'].year}_{t['entry'].hour//4*4:02d}-{t['entry'].hour//4*4+4:02d}"),('weekday',lambda t:t['entry'].strftime('%a')),('exit_year_direction',lambda t:f"{t['exit'].year}_{t['direction']}"),('risk_bucket',lambda t:'<=1%' if t['risk']<=1.00001 else ('1-5%' if t['risk']<=5.00001 else '>5%'))]:
        g=defaultdict(list)
        for t in ts:g[func(t)].append(t)
        for v,sub in sorted(g.items()):groups.append(dict(run=key,group=group,value=v,**metrics(sub)))
    return summary,groups
def write(dest,rows):
    with dest.open('w',newline='',encoding='utf-8') as f:
        w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
if __name__=='__main__':
    source,dest=map(Path,sys.argv[1:]);dest.mkdir(parents=True,exist_ok=True)
    results=[audit(p) for p in sorted(source.rglob('*.xlsx'))]
    assert len(results)==6 and len({s['run'] for s,g in results})==6
    write(dest/'summary.csv',[s for s,g in sorted(results,key=lambda r:r[0]['run'])])
    write(dest/'groups.csv',[x for s,g in sorted(results,key=lambda r:r[0]['run']) for x in g])
    print('Reconciled',sum(s['trades'] for s,g in results),'trades;',sum(s['ticks'] for s,g in results),'ticks across runs')
