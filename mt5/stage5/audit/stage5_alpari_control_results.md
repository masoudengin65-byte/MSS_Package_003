# Stage 5 MT5 Alpari demo reports — aggregate observations

M15 2024-12-20 through 2026-12-20; 98% real ticks reported; independent 10,000 USD runs, risk target 1%, cap 5%, RR 2. Research only.

| Test | Trades | Net USD | Equity relative DD | PF | Notes |
|---|---:|---:|---:|---:|---|
| EURUSD sequence control | 71 | 1232.18 | 7.13% | 1.262568 | Stage 4: 1242.66; journal not matched |
| XAUUSD baseline control | 542 | 3163.06 | 17.13% | 1.093846 | Journal submitted separately had final balance 13317.05, not report 13163.06; unmatched |
| XAUUSD retest control | 46 | 411.16 | 8.28% | 1.151424 | Matching journal, 46 fills, 0 min-lot exceptions, 0 cap breaches, actual risk 0.617920–1.043610%; 3 >1% |
| XAUUSD baseline buy only | 401 | 5721.74 | 16.28% | 1.172505 | Matching journal, 401 fills, 2 min-lot exceptions, 0 cap breaches, actual risk 0.519937–1.339295%; 61 >1% |

XAU buy-only exit-year net: 2024 partial -202.32 (5), 2025 +4684.54 (232), 2026 +1239.52 (164). Observed profit deterioration, in-sample, not proof of future efficacy. Filter changes trade opportunities and exposure; results are independent runs rather than a subset comparison. Journal summary reports cap breaches; actual stop risk after fill is not guaranteed realized loss. No raw private reports, account identifiers or journals are stored. Test delivery and delay assumptions not established; no causal explanation for control differences.
