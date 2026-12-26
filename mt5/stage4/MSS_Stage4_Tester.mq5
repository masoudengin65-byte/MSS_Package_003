#property strict
#property version "0.10"
#include <Trade/Trade.mqh>
enum StrategyMode { BASELINE=0, SEQUENCE=1, RETEST=2 };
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
CTrade trade;
datetime seen=0,turnTime=0,pendingTime=0;
int turn=0,pending=0,age=0,page=0,atrHandle=INVALID_HANDLE;
double turnStop=0,pendingStop=0,pendingLevel=0;
int signals=0,rejected=0,exceptions=0;
void ResetState(){turn=0;pending=0;age=0;page=0;}
int OnInit(){
 if(!MQLInfoInteger(MQL_TESTER)){Print("TESTER_ONLY");return INIT_FAILED;}
 if(_Period!=PERIOD_M15 || TargetRisk<=0 || MaxRisk<TargetRisk || MaxRisk>5 || RewardRisk<=0 || ATRBuffer<0 || TurnBars<1 || RetestBars<1 || LondonStartServer<0 || LondonEndServer>24 || LondonStartServer>=LondonEndServer || DeviationPoints<0) return INIT_PARAMETERS_INCORRECT;
 atrHandle=iATR(_Symbol,PERIOD_M15,14); if(atrHandle==INVALID_HANDLE)return INIT_FAILED;
 trade.SetExpertMagicNumber(Magic);trade.SetDeviationInPoints(DeviationPoints);trade.SetTypeFillingBySymbol(_Symbol);trade.SetAsyncMode(false);return INIT_SUCCEEDED;
}
void OnDeinit(const int reason){if(atrHandle!=INVALID_HANDLE)IndicatorRelease(atrHandle);PrintFormat("MSS_SUMMARY signals=%d rejected=%d min_volume_exceptions=%d",signals,rejected,exceptions);}
void Reject(string why){rejected++;Print("MSS_REJECT ",why);}
void Enter(int d,double stop,double atr,datetime entryTime){
 signals++; MqlDateTime t;TimeToStruct(entryTime,t);
 if(LondonOnly && (t.hour<LondonStartServer || t.hour>=LondonEndServer)){Reject("SESSION");return;}
 if(PositionSelect(_Symbol)){Reject("POSITION_EXISTS");return;}
 MqlTick q;if(!SymbolInfoTick(_Symbol,q)){Reject("NO_TICK");return;}
 double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE),vmin=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),vmax=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX),vs=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
 double equity=AccountInfoDouble(ACCOUNT_EQUITY);if(tick<=0||vs<=0||vmin<=0||vmax<vmin||equity<=0){Reject("INVALID_SPEC");return;}
 double entry=d>0?q.ask:q.bid;double buffer=MathCeil(atr*ATRBuffer/tick)*tick;
 double sl=NormalizeDouble(d>0?MathFloor((stop-buffer)/tick)*tick:MathCeil((stop+buffer)/tick)*tick,_Digits);
 double distance=d*(entry-sl);if(distance<=0){Reject("INVALID_STOP");return;}
 double tp=NormalizeDouble(d>0?MathCeil((entry+RewardRisk*distance)/tick)*tick:MathFloor((entry-RewardRisk*distance)/tick)*tick,_Digits);
 double minDist=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point;
 double exitQuote=d>0?q.bid:q.ask;if(d*(exitQuote-sl)<=0||d*(exitQuote-sl)<minDist||d*(tp-exitQuote)<minDist){Reject("BROKER_STOP_DISTANCE");return;}
 ENUM_ORDER_TYPE side=d>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
 double loss=0; if(!OrderCalcProfit(side,_Symbol,vmin,entry,sl,loss)||loss>=0){Reject("RISK_CALC_FAILED");return;}
 double raw=equity*TargetRisk/100*vmin/(-loss);bool exception=raw<vmin;
 double vol=NormalizeDouble(MathMax(vmin,MathFloor(MathMin(raw,vmax)/vs+1e-9)*vs),8);
 if(vol>vmax||!OrderCalcProfit(side,_Symbol,vol,entry,sl,loss)||loss>=0){Reject("VOLUME_CALC_FAILED");return;}
 double risk=-loss/equity*100;if(risk>MaxRisk+1e-9){Reject("MIN_VOLUME_EXCEEDS_MAX_RISK");return;}
 double margin=0;if(!OrderCalcMargin(side,_Symbol,vol,entry,margin)||margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE)){Reject("MARGIN");return;}
 if(exception)exceptions++;
 bool ok=d>0?trade.Buy(vol,_Symbol,0,sl,tp,"MSS4"):trade.Sell(vol,_Symbol,0,sl,tp,"MSS4");
 uint rc=trade.ResultRetcode();PrintFormat("MSS_ORDER mode=%d dir=%d volume=%.8f planned_risk=%.6f sl=%.*f tp=%.*f retcode=%u",Mode,d,vol,risk,_Digits,sl,_Digits,tp,rc);
 if(!ok || (rc!=TRADE_RETCODE_DONE && rc!=TRADE_RETCODE_DONE_PARTIAL))Reject("TRADE_RETCODE");
}
void OnTick(){
 datetime now=iTime(_Symbol,PERIOD_M15,0);if(now==0||now==seen)return;
 MqlRates b[];ArraySetAsSeries(b,true);int n=CopyRates(_Symbol,PERIOD_M15,1,500,b);if(n<200)return;
 double av[1];if(CopyBuffer(atrHandle,0,1,1,av)!=1)return;
 if(seen!=0 && now-seen!=900)ResetState();seen=now;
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
 if(Mode==BASELINE){if(bos!=0)Enter(bos,stop,av[0],now);return;}
 if(b[0].time-b[1].time!=900){ResetState();return;}
 if(turn!=0){age++;if(age>TurnBars||(turn>0?b[0].low<=turnStop+eps:b[0].high>=turnStop-eps))turn=0;}
 double cl=ch==1?ph:pl;
 if(ch!=0&&ch*(b[1].close-cl)<=eps&&ch*(b[0].close-cl)>eps){turn=ch;age=0;turnStop=ch>0?lo:hi;pending=0;}
 int fire=0;double fireStop=0;
 if(pending!=0){page++;if(page>RetestBars||(pending>0?b[0].low<=pendingStop+eps:b[0].high>=pendingStop-eps)||bos==-pending)pending=0;
 else if(b[0].low-eps<=pendingLevel&&b[0].high+eps>=pendingLevel){if(pending*(b[0].close-pendingLevel)>eps){fire=pending;fireStop=pendingStop;}pending=0;}}
 if(bos!=0&&bos*(b[1].close-level)<=eps&&bos*(b[0].close-level)>eps&&turn!=0){if(turn==bos){if(Mode==SEQUENCE){fire=bos;fireStop=stop;}else{pending=bos;pendingLevel=level;pendingStop=stop;page=0;}}turn=0;}
 if(fire!=0)Enter(fire,fireStop,av[0],now);
}
