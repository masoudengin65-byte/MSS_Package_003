"""Offline checks for English MT5 strategy tester HTML. Python 3.10+."""
import html
import re
import sys
from pathlib import Path
from decimal import Decimal as D

ROOT = Path(__file__).resolve().parent
BASE = 'M15 (2024.12.20 - 2026.12.20)'
OLD = 'M15 (2022.12.20 - 2024.12.20)'


def require(condition, msg):
    if not condition:
        raise ValueError(msg)


def number(s):
    return D(''.join(s.split()))


def read(path):
    data = Path(path).read_bytes()
    source = data.decode('utf-16' if data.startswith((b'\xff\xfe', b'\xfe\xff')) else 'utf-8-sig')
    rows = [[html.unescape(re.sub('<[^>]+>', '', c)).strip()
             for c in re.findall('<t[dh][^>]*>(.*?)</t[dh]>', tr, re.S | re.I)]
            for tr in re.findall('<tr[^>]*>(.*?)</tr>', source, re.S | re.I)]
    fields = {k: v for row in rows for k, v in zip(row[::2], row[1::2]) if k.endswith(':')}
    fields['server'] = rows[1][0]
    start = rows.index(['Deals'])
    deals = [r for r in rows[start+1:] if len(r) >= 12 and r[4] in ('in', 'out')]
    require(len(deals) == 2*int(number(fields['Total Trades:'])) > 0, 'Incomplete or split trades')
    for a, b in zip(deals[::2], deals[1::2]):
        require(a[4]=='in' and b[4]=='out' and a[5]==b[5] and a[2]==b[2]==fields['Symbol:'],
                'Expected one symbol and full closes')
    require(sum(sum(map(number, r[8:11])) for r in deals)==number(fields['Total Net Profit:']),
            'Unreconciled net, check fees or separate balance operations')
    settings = [r[1] for r in rows[:start] if len(r)==2 and '=' in r[1]]
    return fields, settings, deals


def check(report, role):
    f, p, deals = report
    expected = next((ROOT/'presets').glob('11_*.set')).read_text(encoding='utf-8-sig').splitlines()
    require(p == expected, 'Inputs do not match preset 11')
    for k, value in {'Expert:':'MSS_Stage6_Tester','Symbol:':'EURUSD','Currency:':'USD',
                     'Leverage:':'1:100','Period:':OLD if role=='C' else BASE}.items():
        require(f[k]==value, 'Mismatch '+k)
    require(number(f['Initial Deposit:'])==10000 and 'real ticks' in f['History Quality:'].lower(),
            'Check deposit and real ticks')
    for r in deals:
        target = 0 if role=='A' else -3*number(r[5])
        require(abs(number(r[8])-target)<=D('0.005'), 'Unexpected commission at '+r[0])
    n = len(deals)//2
    net = number(f['Total Net Profit:'])
    dd = number(f['Equity Drawdown Relative:'].split('%')[0])
    profits = [sum(map(number,a[8:11]+b[8:11])) for a,b in zip(deals[::2],deals[1::2])]
    losses = -sum(min(0,v) for v in profits)
    gross = sum(max(0,v) for v in profits)
    screening = n>=50 and net>0 and dd<=15 and gross>=D('1.15')*losses
    print(role, 'trades', n, 'net', net, 'commission', sum(number(r[8]) for r in deals),
          'PF_after_cost', round(gross/losses,4) if losses else 'NA', 'equityDD%', dd, 'quality', f['History Quality:'],
          'screen', screening)
    return net


def compare(reports):
    a, b = reports[:2]
    for k in ('server','History Quality:', 'Bars:', 'Ticks:', 'Company:'):
        require(a[0][k]==b[0][k], 'Different data or build '+k)
    x = check(a,'A')
    y = check(b,'B')
    print('B minus A net USD', y-x)
    if len(reports)==3:
        check(reports[2],'C')
        require(max(r[0] for r in reports[2][2])<'2024.12.20', 'Holdout overlap')
    print('Report checks complete. Verify delay, original tick source, logs and unseen dates manually.')


if __name__ == '__main__':
    try:
        paths = sys.argv[1:]
        if not paths:
            paths = [next((ROOT/(name+ext) for ext in ('.html','.htm') if (ROOT/(name+ext)).exists()), None)
                     for name in 'ABC']
            if paths[-1] is None:
                paths.pop()
        require(len(paths) in (2,3) and all(paths), 'Place A.html and B.html beside check.py. C.html is optional.')
        compare([read(p) for p in paths])
    except Exception as error:
        sys.exit('CHECK FAILED: '+str(error))
