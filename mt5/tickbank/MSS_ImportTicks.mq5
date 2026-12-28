#property strict
#property version "1.000"
#property script_show_inputs
#property description "Offline UTC research only. Creates a NEW custom symbol. Never trades."
enum Market {FX_EURUSD=0,METAL_XAUUSD=1};
input Market Instrument=FX_EURUSD;
input string BrokerTemplate="";
input string FirstMonth="2025-01";
input string LastMonth="2025-01";
input string Tag="A";

struct Quote { long ms; double bid; double ask; };
string sym,folder;
int precision;
double grid;
int MonthNo(string v){
 if(StringLen(v)!=7 || StringSubstr(v,4,1)!="-")return -1;
 int y=(int)StringToInteger(StringSubstr(v,0,4)),m=(int)StringToInteger(StringSubstr(v,5));
 if(m<1 || m>12 || y<2020 || (y==2020 && m<9) || y>2026 || (y==2026 && m>1) || v!=StringFormat("%04d-%02d",y,m))return -1;
 return y*12+m-1;
}
string MonthName(int n){return StringFormat("%04d-%02d",n/12,1+n%12);}
long StartMs(int n){return 1000*(long)StringToTime(StringFormat("%04d.%02d.01 00:00",n/12,1+n%12));}
bool SaveDay(MqlTick &ticks[],int count){
 if(count<1)return true;
 MqlRates bars[];ArrayResize(bars,1440);ZeroMemory(bars);
 int j=-1;
 for(int k=0;k<count;k++){
  datetime tm=(datetime)((long)ticks[k].time/60*60);
  double b=ticks[k].bid;
  int spread=(int)MathRound((ticks[k].ask-b)/grid);
  if(j<0 || bars[j].time!=tm){
   j++;if(j>=1440)return false;
   bars[j].time=tm;bars[j].open=b;bars[j].high=b;bars[j].low=b;bars[j].spread=spread;
  }
  bars[j].high=MathMax(bars[j].high,b);bars[j].low=MathMin(bars[j].low,b);
  bars[j].close=b;bars[j].tick_volume++;
  if(spread<bars[j].spread)bars[j].spread=spread;
 }
 long first=ticks[0].time_msc,last=ticks[count-1].time_msc;
 if(CustomTicksReplace(sym,first,last,ticks,(uint)count)!=count)return false;
 if(CustomRatesUpdate(sym,bars,(uint)(j+1))!=j+1)return false;
 MqlTick check[];
 int got=CopyTicksRange(sym,check,COPY_TICKS_ALL,(ulong)first,(ulong)last);
 if(got!=count){PrintFormat("VERIFY expected=%d got=%d",count,got);return false;}
 for(int i=0;i<count;i++){
  if(check[i].time_msc!=ticks[i].time_msc || MathAbs(check[i].bid-ticks[i].bid)>grid/10 ||
     MathAbs(check[i].ask-ticks[i].ask)>grid/10)return false;
 }
 return true;
}
bool ImportOne(int f,int month){
 long total=FileReadLong(f),lower=StartMs(month),upper=StartMs(month+1),prev=0;
 if(total<=0 || total>100000000 || FileSize(f)!=(ulong)(8+total*24))return false;
 Quote buf[];MqlTick ticks[];
 int n=0;
 double bid=0,ask=0;
 for(long pos=0;pos<total && !IsStopped();){
  int take=(int)MathMin(50000,total-pos);
  if(FileReadArray(f,buf,0,take)!=(uint)take)return false;
  for(int i=0;i<take;i++){
   long t=buf[i].ms;
   double b=buf[i].bid,a=buf[i].ask;
   if(t<lower || t>=upper || t<prev || !MathIsValidNumber(a) || !MathIsValidNumber(b) ||
      b<=0 || a<b || MathAbs(NormalizeDouble(b,precision)-b)>grid/100 ||
      MathAbs(NormalizeDouble(a,precision)-a)>grid/100)return false;
   if(n>0 && t/86400000!=prev/86400000){
    if(!SaveDay(ticks,n))return false;
    n=0;
   }
   if(n>=ArraySize(ticks) && ArrayResize(ticks,n+50000)<0)return false;
   ZeroMemory(ticks[n]);ticks[n].time_msc=t;ticks[n].time=(datetime)(t/1000);
   ticks[n].bid=b;ticks[n].ask=a;
   if(b!=bid)ticks[n].flags|=TICK_FLAG_BID;
   if(a!=ask)ticks[n].flags|=TICK_FLAG_ASK;
   prev=t;bid=b;ask=a;n++;
  }
  pos+=take;
 }
 if(IsStopped() || !SaveDay(ticks,n))return false;
 PrintFormat("MSS_VERIFIED %s %s ticks=%I64d",sym,MonthName(month),total);
 return true;
}
void OnStart(){
 string base=Instrument==FX_EURUSD?"EURUSD":"XAUUSD";
 string origin=BrokerTemplate==""?base:BrokerTemplate;
 int first=MonthNo(FirstMonth),last=MonthNo(LastMonth);
 if(first<0 || last<first || StringLen(Tag)<1 || StringLen(Tag)>8){Print("Invalid date range or tag");return;}
 sym="MSS_"+base+"_UTC_"+Tag;
 folder="MSSBank\\"+base+"_";
 bool custom=false;
 if(SymbolExist(sym,custom)){Print("Already exists. Use a fresh Tag. No changes made.");return;}
 if(!SymbolExist(origin,custom) || custom || !SymbolSelect(origin,true) ||
    SymbolInfoString(origin,SYMBOL_CURRENCY_PROFIT)!="USD" ||
    StringFind(origin,base)<0){Print("Check broker template symbol");return;}
 for(int m=first;m<=last;m++){
  string file=folder+MonthName(m)+".bin";
  if(!FileIsExist(file)){Print("Missing ",file);return;}
 }
 precision=Instrument==FX_EURUSD?5:3;grid=MathPow(10,-precision);
 if(!CustomSymbolCreate(sym,"MSSBank",origin) ||
    !CustomSymbolSetInteger(sym,SYMBOL_DIGITS,precision) ||
    !CustomSymbolSetInteger(sym,SYMBOL_CHART_MODE,SYMBOL_CHART_MODE_BID) ||
    !CustomSymbolSetDouble(sym,SYMBOL_TRADE_TICK_SIZE,grid) ||
    !SymbolSelect(sym,true)){Print("Setup failed ",GetLastError());return;}
 for(int m=first;m<=last;m++){
  int f=FileOpen(folder+MonthName(m)+".bin",FILE_READ|FILE_BIN);
  if(f==INVALID_HANDLE){Print("Cannot read month ",m);return;}
  ResetLastError();
  bool ok=ImportOne(f,m);int err=GetLastError();FileClose(f);
  if(!ok || IsStopped()){Print("INCOMPLETE: do not use ",sym," ",MonthName(m)," error=",err);return;}
 }
 Print("MSS_COMPLETE ",sym," UTC. Verify sessions, contract, swaps and commission.");
}
