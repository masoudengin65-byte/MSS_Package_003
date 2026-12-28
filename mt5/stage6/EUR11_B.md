# EURUSD M15 preset 11 – charged B versus A

2026-12-28. Tested 2024-12-20 through 2026-12-20 (exclusive), USD 10000. Both reports match inputs and bar/tick counts. All 142 B deal rows agree across HTML and XLSX. Times, directions and prices match A exactly. A journal incomplete, so latency setting was not independently confirmed.

| Metric | A | B |
|---|---:|---:|
| Entry lots | 41.11 | 40.65 |
| Trading P/L before swap and commission | 1223.25 | 1201.93 |
| Swap | -63.51 | -62.93 |
| Commission | 0 | -243.90 |
| Net USD | 1159.74 | 895.10 |
| PF after costs | 1.2722 | 1.2047 |
| Relative equity DD % | 6.71 | 7.01 |

Verified USD 3 per lot on each side for every fill. B journal agrees with booked costs and net. 34 of 71 trades changed volume. USD 264.64 lower net includes 243.90 commission and 20.74 lower pre-commission result including swap. 148 signals, 77 rejects, 71 filled, 28 wins. Peak estimated stop risk 0.984882%, no minimum-volume exceptions or cap breaches.

39 buys net USD 53.55, 32 sells USD 841.55. By exit year 2024 +179.04, 2025 +443.88, 2026 +272.18. Journal reports real ticks begin 2025-01-02. Excluding the earlier buy statically gives 70 trades, USD 716.06 net and PF 1.1637. Buys alone then net -125.49. This is a sensitivity check, not an independent rerun.

Original screen passed in sample. No independent validation yet. Verify new data coverage before C. The proposed 2022–24 interval lacks real tick coverage on the reported feed.
