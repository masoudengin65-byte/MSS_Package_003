#property strict
#property version "1.650"
#property description "MSS Stage 6.5 MTF - strategy tester only"
#include <Trade/Trade.mqh>
enum StrategyMode { BASELINE=0, SEQUENCE=1, RETEST=2 };
enum DirectionMode { BOTH=0, BUY_ONLY=1, SELL_ONLY=2 };
enum BiasMode { EMA_CLOSE=0, SWING_STRUCTURE=1, RANGE_BREAK=2, CANDLE_BODY=3 };
input ENUM_TIMEFRAMES EntryTF=PERIOD_M15;
input ENUM_TIMEFRAMES MainTF=PERIOD_CURRENT;
input ENUM_TIMEFRAMES ConfirmTF=PERIOD_CURRENT;
input BiasMode Bias=EMA_CLOSE;
input StrategyMode Mode=SEQUENCE;
input double TargetRisk=1.0;
input double MaxRisk=5.0;
input double RewardRisk=2.0;
input double ATRBuffer=0.0;
input bool LondonOnly=true;
input int LondonStartServer=10;
input int LondonEndServer=19;
input int TurnBars=24;
input int RetestBars=8;
input ulong Magic=940001;
input int DeviationPoints=10;
input DirectionMode Direction=BOTH;

input int TrendEMAPeriod=50;
input bool FreshBaselineBOS=false;
input double MaxSpreadStopRatio=0.0; // 0 disables; 0.10 = spread <= 10% of stop distance
input int RiskReservePoints=0; // adverse entry-price reserve; 0 for comparison
input double CommissionReservePerLot=0.0; // estimated round-trip account currency

CTrade trade;
datetime seen=0,turnTime=0,pendingTime=0;
int turn=0,pending=0,age=0,page=0,atrHandle=INVALID_HANDLE;
double turnStop=0,pendingStop=0,pendingLevel=0;
int signals=0,rejected=0,exceptions=0,filled=0,capBreaches=0;
int overCap=0,overTarget=0,badException=0;
bool riskHalt=false;
int mainMA=INVALID_HANDLE,confirmMA=INVALID_HANDLE;
int stepSeconds=0,overOne=0;
double maxFillRisk=0;
bool SetupBias(ENUM_TIMEFRAMES tf,int &handle){
 if(tf==PERIOD_CURRENT)return true;
 if(Bias!=EMA_CLOSE)return true;
 handle=iMA(_Symbol,tf,TrendEMAPeriod,0,MODE_EMA,PRICE_CLOSE);
 return handle!=INVALID_HANDLE;
}
// Return 2 for missing data, 0 for neutral and +/-1 for direction.
int ClosedBias(ENUM_TIMEFRAMES tf,int handle,datetime at){
 MqlRates h[];ArraySetAsSeries(h,true);
 int need=Bias==SWING_STRUCTURE?100:(Bias==RANGE_BREAK?21:1);
 datetime current=iTime(_Symbol,tf,0);
 if(current<=0 || current>at || at>=current+PeriodSeconds(tf))return 2;
 if(CopyRates(_Symbol,tf,1,need,h)!=need || h[0].time+PeriodSeconds(tf)>at)return 2;
 if(Bias==SWING_STRUCTURE){
  int nh=0,nl=0;
  double hi=0,lo=0,ph=0,pl=0;
  for(int i=2;i<need-2;i++){
   bool top=true,bot=true;
   for(int j=i-2;j<=i+2;j++){
    if(i==j)continue;
    if(h[j].high>=h[i].high)top=false;
    if(h[j].low<=h[i].low)bot=false;
   }
   if(top){if(nh==0)hi=h[i].high;else if(nh==1)ph=h[i].high;nh++;}
   else if(bot){if(nl==0)lo=h[i].low;else if(nl==1)pl=h[i].low;nl++;}
   if(nh>=2 && nl>=2)return hi>ph && lo>pl?1:(hi<ph && lo<pl?-1:0);
  }
  return 0;
 }
 if(Bias==RANGE_BREAK){
  double high=h[1].high,low=h[1].low;
  for(int i=2;i<need;i++){high=MathMax(high,h[i].high);low=MathMin(low,h[i].low);}
  return h[0].close>high?1:(h[0].close<low?-1:0);
 }
 double refPrice=h[0].open;
 if(Bias==EMA_CLOSE){
  double ma[1];
  if(BarsCalculated(handle)<TrendEMAPeriod+1 || CopyBuffer(handle,0,1,1,ma)!=1 ||
     !MathIsValidNumber(ma[0]) || ma[0]==EMPTY_VALUE)return 2;
  refPrice=ma[0];
 }
 return h[0].close>refPrice?1:(h[0].close<refPrice?-1:0);
}
void ResetState(){turn=0;pending=0;age=0;page=0;}
int OnInit(){
 if(!MQLInfoInteger(MQL_TESTER)){Print("TESTER_ONLY");return INIT_FAILED;}
 if(_Period!=EntryTF || (EntryTF!=PERIOD_M5 && EntryTF!=PERIOD_M15 && EntryTF!=PERIOD_M30 && EntryTF!=PERIOD_H1) || TargetRisk<=0 || TargetRisk>1.0 || MaxRisk<TargetRisk || MaxRisk>5 || RewardRisk<=0 || ATRBuffer<0 || TurnBars<1 || RetestBars<1 || LondonStartServer<0 || LondonEndServer>24 || LondonStartServer>=LondonEndServer || DeviationPoints<0 || TrendEMAPeriod<2 || MaxSpreadStopRatio<0 || MaxSpreadStopRatio>1 || RiskReservePoints<0 || CommissionReservePerLot<0) return INIT_PARAMETERS_INCORRECT;
 stepSeconds=PeriodSeconds(EntryTF);
 if(MainTF!=PERIOD_CURRENT && PeriodSeconds(MainTF)<=stepSeconds)return INIT_PARAMETERS_INCORRECT;
 if(ConfirmTF!=PERIOD_CURRENT && (MainTF==PERIOD_CURRENT || PeriodSeconds(ConfirmTF)<=stepSeconds ||
    PeriodSeconds(ConfirmTF)>=PeriodSeconds(MainTF)))return INIT_PARAMETERS_INCORRECT;
 atrHandle=iATR(_Symbol,EntryTF,14);
 if(atrHandle==INVALID_HANDLE || !SetupBias(MainTF,mainMA) || !SetupBias(ConfirmTF,confirmMA))return INIT_FAILED;
 PrintFormat("MSS65_CONFIG symbol=%s entry=%s main=%s confirm=%s rule=%s equity=%.2f min=%.8f step=%.8f",
  _Symbol,EnumToString(EntryTF),EnumToString(MainTF),EnumToString(ConfirmTF),EnumToString(Bias),
  AccountInfoDouble(ACCOUNT_EQUITY),SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP));
 trade.SetExpertMagicNumber(Magic);trade.SetDeviationInPoints(DeviationPoints);trade.SetTypeFillingBySymbol(_Symbol);trade.SetAsyncMode(false);return INIT_SUCCEEDED;
}
void OnDeinit(const int reason){if(atrHandle!=INVALID_HANDLE)IndicatorRelease(atrHandle);if(mainMA!=INVALID_HANDLE)IndicatorRelease(mainMA);
 if(confirmMA!=INVALID_HANDLE)IndicatorRelease(confirmMA);
 PrintFormat("MSS65_RISK peak_pct=%.8f over_target=%d halted=%d",maxFillRisk,overOne,(int)riskHalt);
 PrintFormat("MSS65_LIMITS cap=%d target=%d invalid_exception=%d",overCap,overTarget,badException);
 PrintFormat("MSS65_SUMMARY signals=%d rejected=%d filled=%d filled_min_volume_exceptions=%d cap_breaches=%d",signals,rejected,filled,exceptions,capBreaches);}
void Reject(string why){rejected++;Print("MSS_REJECT ",why);}
void Enter(int d,double stop,double atr,datetime entryTime){
 if(!MQLInfoInteger(MQL_TESTER))return;
 signals++; MqlDateTime t;TimeToStruct(entryTime,t);
 if(riskHalt){Reject("RISK_HALT");return;}
 if((Direction==BUY_ONLY&&d<0)||(Direction==SELL_ONLY&&d>0)){Reject("DIRECTION");return;}
 if(MainTF!=PERIOD_CURRENT){
  int m=ClosedBias(MainTF,mainMA,entryTime);
  if(m!=d){Reject(m==2?"MAIN_NOT_READY":"MAIN_FILTER");return;}
 }
 if(ConfirmTF!=PERIOD_CURRENT){
  int c=ClosedBias(ConfirmTF,confirmMA,entryTime);
  if(c!=d){Reject(c==2?"CONFIRM_NOT_READY":"CONFIRM_FILTER");return;}
 }
 if(LondonOnly && (t.hour<LondonStartServer || t.hour>=LondonEndServer)){Reject("SESSION");return;}
 if(PositionSelect(_Symbol)){Reject("POSITION_EXISTS");return;}
 MqlTick q;if(!SymbolInfoTick(_Symbol,q)){Reject("NO_TICK");return;}
 double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE),vmin=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),vmax=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX),vs=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
 double equity=AccountInfoDouble(ACCOUNT_EQUITY);if(tick<=0||vs<=0||vmin<=0||vmax<vmin||equity<=0){Reject("INVALID_SPEC");return;}
 double entry=d>0?q.ask:q.bid;double buffer=MathCeil(atr*ATRBuffer/tick)*tick;
 double sl=NormalizeDouble(d>0?MathFloor((stop-buffer)/tick)*tick:MathCeil((stop+buffer)/tick)*tick,_Digits);
 double distance=d*(entry-sl);if(distance<=0){Reject("INVALID_STOP");return;}
 if(MaxSpreadStopRatio>0 && (q.ask-q.bid)/distance>MaxSpreadStopRatio){Reject("SPREAD_STOP_RATIO");return;}
 double tp=NormalizeDouble(d>0?MathCeil((entry+RewardRisk*distance)/tick)*tick:MathFloor((entry-RewardRisk*distance)/tick)*tick,_Digits);
 double minDist=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point;
 double exitQuote=d>0?q.bid:q.ask;if(d*(exitQuote-sl)<=0||d*(exitQuote-sl)<minDist||d*(tp-exitQuote)<minDist){Reject("BROKER_STOP_DISTANCE");return;}
 ENUM_ORDER_TYPE side=d>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
 double riskEntry=entry+d*RiskReservePoints*_Point;
 if(riskEntry<=0){Reject("INVALID_RISK_ENTRY");return;}
 double loss=0; if(!OrderCalcProfit(side,_Symbol,vmin,riskEntry,sl,loss)||loss>=0){Reject("RISK_CALC_FAILED");return;}
 loss-=CommissionReservePerLot*vmin;
 double minLoss=-loss;
 double raw=equity*TargetRisk/100*vmin/(-loss);bool exception=raw<vmin;
 double vol=NormalizeDouble(MathMax(vmin,MathFloor(MathMin(raw,vmax)/vs+1e-9)*vs),8);
 if(vol>vmax||!OrderCalcProfit(side,_Symbol,vol,riskEntry,sl,loss)||loss>=0){Reject("VOLUME_CALC_FAILED");return;}
 loss-=CommissionReservePerLot*vol;
 double risk=-loss/equity*100;
 // Only the minimum tradable volume can exceed the target.
 string reason="";
 if(risk>MaxRisk+1e-9){reason="RISK_LIMIT_CAP";overCap++;}
 else if(!exception && risk>TargetRisk+1e-9){reason="RISK_LIMIT_TARGET";overTarget++;}
 else if(exception && MathAbs(vol-vmin)>1e-8){reason="RISK_LIMIT_EXCEPTION";badException++;}
 if(reason!=""){
  PrintFormat("MSS65_DETAIL %s dir=%d equity=%.8f entry=%.10f riskEntry=%.10f sl=%.10f min=%.8f step=%.8f raw=%.12f vol=%.8f minLoss=%.10f loss=%.10f riskPct=%.12f targetPct=%.8f capPct=%.8f exception=%d",
   _Symbol,d,equity,entry,riskEntry,sl,vmin,vs,raw,vol,minLoss,-loss,risk,TargetRisk,MaxRisk,(int)exception);
  Reject(reason);return;
 }
 double margin=0;if(!OrderCalcMargin(side,_Symbol,vol,entry,margin)||margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE)){Reject("MARGIN");return;}
 bool ok=d>0?trade.Buy(vol,_Symbol,0,sl,tp,"MSS65"):trade.Sell(vol,_Symbol,0,sl,tp,"MSS65");
 uint rc=trade.ResultRetcode();PrintFormat("MSS_ORDER mode=%d dir=%d volume=%.8f planned_risk=%.6f sl=%.*f tp=%.*f retcode=%u",Mode,d,vol,risk,_Digits,sl,_Digits,tp,rc);
 if(!ok || (rc!=TRADE_RETCODE_DONE && rc!=TRADE_RETCODE_DONE_PARTIAL)){Reject("TRADE_RETCODE");return;}
 filled++;if(exception)exceptions++;
 // Independent post-fill audit, using actual open position and attached SL.
 // A breach halts future entries; the existing protective SL remains active.
 if(!PositionSelect(_Symbol) || PositionGetInteger(POSITION_MAGIC)!=(long)Magic){
  riskHalt=true;Print("MSS65_RISK_AUDIT_FAILED no matching position");return;
 }
 double actualSL=PositionGetDouble(POSITION_SL), actualPrice=PositionGetDouble(POSITION_PRICE_OPEN);
 double actualVol=PositionGetDouble(POSITION_VOLUME), actualLoss=0;
 if(actualSL<=0 || actualVol<=0 || !OrderCalcProfit(side,_Symbol,actualVol,actualPrice,actualSL,actualLoss) || actualLoss>=0){
  riskHalt=true;Print("MSS65_RISK_AUDIT_FAILED invalid fill or SL");return;
 }
 double actualRisk=(-actualLoss+CommissionReservePerLot*actualVol)/equity*100;
 maxFillRisk=MathMax(maxFillRisk,actualRisk);if(actualRisk>TargetRisk+1e-9)overOne++;
 PrintFormat("MSS65_FILL actual_stop_risk_pct=%.6f min_lot_exception=%d",actualRisk,(int)exception);
 if(actualRisk>MaxRisk+1e-9){capBreaches++;riskHalt=true;Print("MSS65_CAP_BREACH: future entries disabled");}
}
void OnTick(){
 datetime now=iTime(_Symbol,EntryTF,0);if(now==0||now==seen)return;
 MqlRates b[];ArraySetAsSeries(b,true);int n=CopyRates(_Symbol,EntryTF,1,500,b);if(n<200)return;
 double av[1];if(CopyBuffer(atrHandle,0,1,1,av)!=1)return;
 if(seen!=0 && now-seen!=stepSeconds)ResetState();seen=now;
 double hi=0,lo=0,ph=0,pl=0;int nh=0,nl=0;
 for(int i=2;i<n-2;i++){
  bool h=true,l=true;for(int j=i-2;j<=i+2;j++){if(j==i)continue;if(b[j].high>=b[i].high)h=false;if(b[j].low<=b[i].low)l=false;}
  if(h){if(nh==0)hi=b[i].high;else if(nh==1)ph=b[i].high;nh++;}
  else if(l){if(nl==0)lo=b[i].low;else if(nl==1)pl=b[i].low;nl++;}
  if(nh>=2&&nl>=2)break;
 }
 if(nh<2||nl<2)return;
 int trend=hi>ph&&lo>pl?1:hi<ph&&lo<pl?-1:0;
 int bos=trend==1&&b[0].close>hi?1:trend==-1&&b[0].close<lo?-1:0;
 int ch=trend==-1&&b[0].close>ph?1:trend==1&&b[0].close<pl?-1:0;
 double level=bos==1?hi:lo,stop=bos==1?lo:hi,eps=_Point*1e-6;
 if(Mode==BASELINE){
  if(bos!=0 && (!FreshBaselineBOS || (b[0].time-b[1].time==stepSeconds && bos*(b[1].close-level)<=eps && bos*(b[0].close-level)>eps)))Enter(bos,stop,av[0],now);
  return;
 }
 if(b[0].time-b[1].time!=stepSeconds){ResetState();return;}
 if(turn!=0){age++;if(age>TurnBars||(turn>0?b[0].low<=turnStop+eps:b[0].high>=turnStop-eps))turn=0;}
 double cl=ch==1?ph:pl;
 if(ch!=0&&ch*(b[1].close-cl)<=eps&&ch*(b[0].close-cl)>eps){turn=ch;age=0;turnStop=ch>0?lo:hi;pending=0;}
 int fire=0;double fireStop=0;
 if(pending!=0){page++;if(page>RetestBars||(pending>0?b[0].low<=pendingStop+eps:b[0].high>=pendingStop-eps)||bos==-pending)pending=0;
 else if(b[0].low-eps<=pendingLevel&&b[0].high+eps>=pendingLevel){if(pending*(b[0].close-pendingLevel)>eps){fire=pending;fireStop=pendingStop;}pending=0;}}
 if(bos!=0&&bos*(b[1].close-level)<=eps&&bos*(b[0].close-level)>eps&&turn!=0){if(turn==bos){if(Mode==SEQUENCE){fire=bos;fireStop=stop;}else{pending=bos;pendingLevel=level;pendingStop=stop;page=0;}}turn=0;}
 if(fire!=0)Enter(fire,fireStop,av[0],now);
}

// Single-symbol tester only. Read actual booked amounts, never change the balance.
double OnTester(){
 double result=TesterStatistics(STAT_PROFIT);
 if(!HistorySelect(0,TimeCurrent())){Print("MSS65_COST_HISTORY_FAILED");return result;}
 double lotsIn=0,lotsOut=0,commission=0,fees=0;
 int total=HistoryDealsTotal();
 for(int i=0;i<total;i++){
  ulong ticket=HistoryDealGetTicket(i);
  if(ticket==0){Print("MSS65_COST_TICKET_FAILED");return result;}
  if(HistoryDealGetString(ticket,DEAL_SYMBOL)!=_Symbol)continue;
  long kind=HistoryDealGetInteger(ticket,DEAL_TYPE);
  if(kind!=DEAL_TYPE_BUY && kind!=DEAL_TYPE_SELL)continue;
  long leg=HistoryDealGetInteger(ticket,DEAL_ENTRY);
  double lots=HistoryDealGetDouble(ticket,DEAL_VOLUME);
  if(leg==DEAL_ENTRY_IN)lotsIn+=lots;
  else if(leg==DEAL_ENTRY_OUT || leg==DEAL_ENTRY_OUT_BY)lotsOut+=lots;
  else {Print("MSS65_COST_UNSUPPORTED_LEG");return result;}
  commission+=HistoryDealGetDouble(ticket,DEAL_COMMISSION);
  fees+=HistoryDealGetDouble(ticket,DEAL_FEE);
 }
 PrintFormat("MSS65_COST lots_in=%.8f lots_out=%.8f booked_commission=%.8f fees=%.8f reserve_model=%.8f net=%.2f",
  lotsIn,lotsOut,commission,fees,-CommissionReservePerLot*(lotsIn+lotsOut)/2,result);
 return result;
}
