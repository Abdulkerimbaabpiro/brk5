//+------------------------------------------------------------------+
//| BreakoutBot.mq5 - XAUUSD breakout EA (demo/test)                 |
//+------------------------------------------------------------------+
#property copyright "Venice"
#property version   "1.10"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\SymbolInfo.mqh>

CTrade      trade;
CSymbolInfo sym;

input group "Risk"
input double InpRiskPercent   = 0.3;
input double InpMaxDailyLoss  = 2.0;
input int    InpMaxSpreadPts  = 120;
input int    InpMaxTradesDay  = 3;

input group "Setup"
input int    InpRangeBars     = 24;
input double InpMinRangeATR   = 1.5;
input double InpMaxRangeATR   = 4.0;
input int    InpATRPeriod     = 14;
input double InpSL_ATR        = 1.8;
input double InpRR            = 1.8;
input bool   InpUseEMA        = true;
input int    InpEMAPeriod     = 200;
input int    InpStartHour     = 9;
input int    InpEndHour       = 18;
input int    InpBlockFrom     = 23;
input int    InpBlockTo       = 1;
input bool   InpUseTrailing   = true;
input double InpTrailATR      = 1.2;

input group "Misc"
input long   InpMagic         = 20261207;
input int    InpSlippage      = 50;

int      g_atr = INVALID_HANDLE, g_ema = INVALID_HANDLE;
datetime g_lastBar = 0, g_day = 0;
double   g_dayStart = 0;
int      g_tradesToday = 0;

int OnInit()
{
   sym.Name(_Symbol);
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpSlippage);
   trade.SetTypeFillingBySymbol(_Symbol);
   g_atr = iATR(_Symbol, PERIOD_CURRENT, InpATRPeriod);
   g_ema = iMA(_Symbol, PERIOD_CURRENT, InpEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(g_atr == INVALID_HANDLE || g_ema == INVALID_HANDLE) return INIT_FAILED;
   g_dayStart = AccountInfoDouble(ACCOUNT_BALANCE);
   g_day = DayStart(TimeCurrent());
   return INIT_SUCCEEDED;
}

void OnDeinit(const int r)
{
   if(g_atr != INVALID_HANDLE) IndicatorRelease(g_atr);
   if(g_ema != INVALID_HANDLE) IndicatorRelease(g_ema);
}

datetime DayStart(datetime t) { return t - (t % 86400); }
double ATR() { double b[]; if(CopyBuffer(g_atr,0,1,1,b)<=0) return 0; return b[0]; }
double EMA() { double b[]; if(CopyBuffer(g_ema,0,1,1,b)<=0) return 0; return b[0]; }

bool InSession()
{
   MqlDateTime d; TimeToStruct(TimeCurrent(), d);
   if(d.day_of_week == 0 || d.day_of_week == 6) return false;
   if(d.day_of_week == 5 && d.hour >= 19) return false;
   bool inRoll = (InpBlockFrom < InpBlockTo)
                 ? (d.hour >= InpBlockFrom || d.hour < InpBlockTo)
                 : (d.hour >= InpBlockFrom && d.hour < InpBlockTo);
   if(inRoll) return false;
   if(InpStartHour < InpEndHour) return (d.hour >= InpStartHour && d.hour < InpEndHour);
   return (d.hour >= InpStartHour || d.hour < InpEndHour);
}

bool HasPosition()
{
   for(int i = PositionsTotal()-1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(!PositionSelectByTicket(tk)) continue;
      if(PositionGetInteger(POSITION_MAGIC) == InpMagic &&
         PositionGetString(POSITION_SYMBOL) == _Symbol) return true;
   }
   return false;
}

double CalcLot(double slDist)
{
   double point  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double tv     = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts     = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double step   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(point<=0 || tv<=0 || ts<=0 || step<=0 || slDist<=0) return 0;

   double vpp  = tv * (point/ts);
   double risk = AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPercent / 100.0;
   double lot  = risk / ((slDist/point) * vpp);
   lot = MathFloor(lot/step) * step;
   lot = MathMin(maxLot, lot);
   if(lot < minLot) return 0;

   double margin = 0;
   if(OrderCalcMargin(ORDER_TYPE_BUY, _Symbol, lot, sym.Ask(), margin) && margin > 0)
   {
      double freeM = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      if(margin > freeM * 0.8)
      {
         lot = MathFloor((lot * (freeM*0.8/margin))/step) * step;
         if(lot < minLot) return 0;
      }
   }
   return NormalizeDouble(lot, 2);
}

void Enter(bool isBuy, double atr)
{
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   int    dg    = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double stops = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * point;

   double price = isBuy ? sym.Ask() : sym.Bid();
   double dist  = MathMax(atr * InpSL_ATR, stops * 1.5);
   double sl = isBuy ? price - dist : price + dist;
   double tp = isBuy ? price + dist*InpRR : price - dist*InpRR;

   double lot = CalcLot(dist);
   if(lot <= 0) return;

   if(isBuy) trade.Buy(lot, _Symbol, 0, NormalizeDouble(sl,dg), NormalizeDouble(tp,dg), "BRK-XAU");
   else      trade.Sell(lot, _Symbol, 0, NormalizeDouble(sl,dg), NormalizeDouble(tp,dg), "BRK-XAU");

   if(trade.ResultRetcode() == TRADE_RETCODE_DONE) g_tradesToday++;
}

void TryBreakout()
{
   double atr = ATR();
   if(atr <= 0) return;

   int hi = iHighest(_Symbol, PERIOD_CURRENT, MODE_HIGH, InpRangeBars, 1);
   int lo = iLowest (_Symbol, PERIOD_CURRENT, MODE_LOW,  InpRangeBars, 1);
   if(hi < 0 || lo < 0) return;

   double rHigh = iHigh(_Symbol, PERIOD_CURRENT, hi);
   double rLow  = iLow (_Symbol, PERIOD_CURRENT, lo);
   double range = rHigh - rLow;

   if(range < atr * InpMinRangeATR) return;
   if(range > atr * InpMaxRangeATR) return;

   double c1 = iClose(_Symbol, PERIOD_CURRENT, 1);
   double em = InpUseEMA ? EMA() : 0;

   if(c1 > rHigh && (!InpUseEMA || em <= 0 || c1 > em)) Enter(true, atr);
   else if(c1 < rLow && (!InpUseEMA || em <= 0 || c1 < em)) Enter(false, atr);
}

void ManageTrailing()
{
   if(!InpUseTrailing) return;
   double atr = ATR();
   if(atr <= 0) return;
   double dist = atr * InpTrailATR;
   int dg = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

   for(int i = PositionsTotal()-1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(!PositionSelectByTicket(tk)) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;

      long   type = PositionGetInteger(POSITION_TYPE);
      double sl   = PositionGetDouble(POSITION_SL);
      double tp   = PositionGetDouble(POSITION_TP);
      double px   = (type == POSITION_TYPE_BUY) ? sym.Bid() : sym.Ask();
      double nsl  = sl;

      if(type == POSITION_TYPE_BUY) { double c = px - dist; if(c > sl && c < px) nsl = c; }
      else                          { double c = px + dist; if((sl == 0 || c < sl) && c > px) nsl = c; }

      if(nsl != sl && nsl > 0) trade.PositionModify(tk, NormalizeDouble(nsl, dg), tp);
   }
}

void CloseAll()
{
   for(int i = PositionsTotal()-1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(!PositionSelectByTicket(tk)) continue;
      if(PositionGetInteger(POSITION_MAGIC) == InpMagic) trade.PositionClose(tk);
   }
}

void OnTick()
{
   if(!sym.RefreshRates()) return;

   if(DayStart(TimeCurrent()) != g_day)
   {
      g_day = DayStart(TimeCurrent());
      g_dayStart = AccountInfoDouble(ACCOUNT_BALANCE);
      g_tradesToday = 0;
   }

   if(AccountInfoDouble(ACCOUNT_EQUITY) < g_dayStart * (1.0 - InpMaxDailyLoss/100.0))
   {
      CloseAll();
      return;
   }

   ManageTrailing();

   datetime bt = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(bt == g_lastBar) return;
   g_lastBar = bt;

   if(!InSession())          return;
   if(HasPosition())         return;
   if(g_tradesToday >= InpMaxTradesDay) return;
   if((int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > InpMaxSpreadPts) return;

   TryBreakout();
}
