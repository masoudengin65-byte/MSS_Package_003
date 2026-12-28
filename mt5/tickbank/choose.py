import sys
from offline import main
sys.argv=[sys.argv[0],'--start',input('Start YYYY-MM: ').strip(),
          '--end',input('End YYYY-MM (inclusive): ').strip(),
          '--symbol',input('EURUSD, XAUUSD or ALL: ').strip().upper()]
if input('Add secondary gold feed for Oct/Dec 2025? [y/N]: ').lower()=='y':
    sys.argv.append('--supplement')
main()
