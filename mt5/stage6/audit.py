"""python audit.py REPORT_DIRECTORY > results.csv. Requires openpyxl.
Only for the original Stage 5 English USD reports, single full fills."""
import csv
import sys
from pathlib import Path
from openpyxl import load_workbook


def preset(sym, p):
    if sym.startswith("XAU"):
        if p["Mode"] == "2":
            return "04" if p["Direction"] == "1" else "02"
        if p["FreshBaselineBOS"] == "true":
            return "10"
        if p["TrendFilter"] == "1":
            return "05"
        return "03" if p["Direction"] == "1" else "00"
    if sym.startswith("EUR"):
        if float(p["CommissionReservePerLot"]):
            return "11"
        if p["LondonOnly"] == "false":
            return "07"
        return "06" if p["Direction"] == "2" else "01"
    return "08" if p["Mode"] == "0" else "09"


def scenario(pairs, cost):
    balance = peak = 10000.
    dd = gain = loss = 0.
    for pnl, lots, year in pairs:
        adjusted = pnl - cost * lots
        balance += adjusted
        peak = max(balance, peak)
        dd = max(dd, 100 * (peak - balance) / peak)
        gain += max(0, adjusted)
        loss -= min(0, adjusted)
    return [round(balance - 10000, 2), round(gain / loss, 4), round(dd, 2)]


results = {}
seen = set()
for file in Path(sys.argv[1]).glob("*.xlsx"):
    book = load_workbook(file, read_only=True, data_only=True)
    rows = list(book.active.values)
    book.close()
    if rows[3][3] != "MSS_Stage5_Tester":
        continue
    sym = rows[4][3]
    assert rows[5][3] == "M15 (2024.12.20 - 2026.12.20)"
    settings = tuple(r[3] for r in rows[6:25])
    key = preset(sym, dict(s.split("=", 1) for s in settings)), sym
    start = next(i for i, r in enumerate(rows) if r[0] == "Deals")
    deals = tuple(r for r in rows[start+2:] if r[4] in ("in", "out"))
    if (settings, deals) in seen:
        continue
    seen.add((settings, deals))
    assert key not in results and len(deals) == 2 * rows[44][3]
    pairs = []
    for a, b in zip(deals[::2], deals[1::2]):
        assert (a[4], b[4]) == ("in", "out") and a[5] == b[5]
        assert a[8] == b[8] == 0
        pairs.append((sum(a[8:11]) + sum(b[8:11]), float(a[5]), b[0][:4]))
    assert abs(sum(p[0] for p in pairs) - rows[32][3]) < .01
    yearly = [round(sum(p for p, v, y in pairs if y == str(year)), 2)
              for year in range(2024, 2027)]
    costs = scenario(pairs, 6) + scenario(pairs, 16) if sym.startswith("EUR") else [""]*6
    results[key] = [*key, len(pairs), rows[32][3], round(rows[36][3], 4),
                    rows[34][11].split("%")[0], *yearly, round(sum(p[1] for p in pairs), 2), *costs]
assert len(results) == 14
writer = csv.writer(sys.stdout, lineterminator="\n")
writer.writerow("set,symbol,N,net,PF,equityDD_pct,exit2024,exit2025,exit2026,lots,net6,PF6,closedDD6_pct,net16,PF16,closedDD16_pct".split(","))
writer.writerows(results[k] for k in sorted(results))
