#property strict
#property version "1.000"
#property description "Read-only broker instrument inventory. No orders or account identifiers."
void OnStart(){
 string name="MSS_Symbols_"+IntegerToString((long)TimeLocal())+"_"+IntegerToString((long)GetTickCount())+".csv";
 int file=FileOpen(name,FILE_WRITE|FILE_CSV|FILE_ANSI,',',CP_UTF8);
 if(file==INVALID_HANDLE){Print("MSS_SURVEY_ERROR ",GetLastError());return;}
 FileWrite(file,"symbol","visible","description","minLot","step","contract","point","tickSize","profitCurrency","swapMode","longSwap","shortSwap","expiration","tradeMode");
 int total=SymbolsTotal(false),rows=0;
 for(int i=0;i<total && !IsStopped();i++){
  string sym=SymbolName(i,false);
  if(sym=="" || (bool)SymbolInfoInteger(sym,SYMBOL_CUSTOM))continue;
  bool visible=(bool)SymbolInfoInteger(sym,SYMBOL_VISIBLE);
  string description=SymbolInfoString(sym,SYMBOL_DESCRIPTION);
  StringReplace(description,","," ");
  StringReplace(description,"\n"," ");
  StringReplace(description,"\r"," ");
  StringReplace(sym,","," ");
  string original=SymbolName(i,false);
  double minLot=SymbolInfoDouble(original,SYMBOL_VOLUME_MIN);
  if(minLot<=0)FileWrite(file,sym,(int)visible,description,"","","","","","","","","","","");
  else FileWrite(file,sym,(int)visible,description,minLot,
    SymbolInfoDouble(original,SYMBOL_VOLUME_STEP),SymbolInfoDouble(original,SYMBOL_TRADE_CONTRACT_SIZE),
    SymbolInfoDouble(original,SYMBOL_POINT),SymbolInfoDouble(original,SYMBOL_TRADE_TICK_SIZE),
    SymbolInfoString(original,SYMBOL_CURRENCY_PROFIT),SymbolInfoInteger(original,SYMBOL_SWAP_MODE),
    SymbolInfoDouble(original,SYMBOL_SWAP_LONG),SymbolInfoDouble(original,SYMBOL_SWAP_SHORT),
    SymbolInfoInteger(original,SYMBOL_EXPIRATION_TIME),SymbolInfoInteger(original,SYMBOL_TRADE_MODE));
  rows++;
 }
 FileClose(file);
 PrintFormat("MSS_SURVEY rows=%d MQL5/Files/%s",rows,name);
}
