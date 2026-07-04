//+------------------------------------------------------------------+
//|                               BossFx SMA Pro Trend EA v2.mq5    |
//|                                     Copyright 2025, BossFx Academy|
//|                                         https://bossfxacademy.com |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//|                     BossFx SMA Bot v2 - FIXED                   |
//|              Professional Version (MT5) - Market Ready           |
//|         Fix: Stop level validation + trailing stop buffer        |
//+------------------------------------------------------------------+
#property strict
#property version   "2.00"
#property description "BossFx SMA Pro Trend EA - Professional Edition"
#include <Trade/Trade.mqh>

CTrade trade;

//======================================
// BOSSFX STRATEGY SETTINGS
//======================================
input int    FastMAPeriod    = 10;
input int    SlowMAPeriod    = 30;
input ENUM_MA_METHOD      MaMethod  = MODE_SMA;
input ENUM_APPLIED_PRICE  MaPrice   = PRICE_CLOSE;

//======================================
// BOSSFX RISK MANAGEMENT
//======================================
input bool   UseRiskPercent       = true;
input double RiskPercent          = 1.0;
input double MaxDailyLossPercent  = 5.0;
input int    MaxTradesPerDay      = 3;

//======================================
// BOSSFX TRADE SETTINGS
//======================================
input int    StopLossPoints    = 1000;
input int    TakeProfitPoints  = 2000;
input int    MaxSpreadPoints   = 30;

//======================================
// BOSSFX FILTERS
//======================================
input bool   UseTradingHours  = true;
input int    StartHour        = 7;
input int    EndHour          = 20;

//======================================
// BOSSFX TRADE MANAGEMENT
//======================================
input bool   UseTrailingStop      = true;
input int    TrailingStopPoints   = 500;
input int    TrailingStepPoints   = 10;   // NEW: minimum move before updating SL
input ulong  MagicNumber          = 20251205;

//--------------------------------------
// GLOBAL VARIABLES
//--------------------------------------
double   StartDayEquity;
datetime CurrentDay;
int      fastMAHandle;
int      slowMAHandle;

//+------------------------------------------------------------------+
//| Expert Initialization                                            |
//+------------------------------------------------------------------+
int OnInit()
{
   StartDayEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   CurrentDay     = iTime(Symbol(), PERIOD_D1, 0);

   fastMAHandle = iMA(Symbol(), 0, FastMAPeriod, 0, MaMethod, MaPrice);
   slowMAHandle = iMA(Symbol(), 0, SlowMAPeriod, 0, MaMethod, MaPrice);

   if(fastMAHandle == INVALID_HANDLE || slowMAHandle == INVALID_HANDLE)
   {
      Print("BossFx Error: Failed to create MA handles");
      return(INIT_FAILED);
   }

   trade.SetExpertMagicNumber(MagicNumber);

   Print("BossFx SMA Pro v2 initialized successfully");
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert Deinitialization                                          |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   IndicatorRelease(fastMAHandle);
   IndicatorRelease(slowMAHandle);
   Comment("");
}

//+------------------------------------------------------------------+
//| Get Broker Minimum Stop Level (THE KEY FIX)                     |
//+------------------------------------------------------------------+
double GetMinStopDistance()
{
   // Get broker's minimum stop level in points
   long stopLevelPoints = SymbolInfoInteger(Symbol(), SYMBOL_TRADE_STOPS_LEVEL);

   // Add a 10-point safety buffer on top of broker minimum
   double minDistance = (stopLevelPoints + 10) * _Point;

   return minDistance;
}

//+------------------------------------------------------------------+
//| Count Trades Today                                               |
//+------------------------------------------------------------------+
int CountTradesToday()
{
   int count = 0;
   datetime dayStart = iTime(Symbol(), PERIOD_D1, 0);

   HistorySelect(dayStart, TimeCurrent());

   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) == MagicNumber)
      {
         ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_IN)
            count++;
      }
   }
   return count;
}

//+------------------------------------------------------------------+
//| Spread Filter                                                    |
//+------------------------------------------------------------------+
bool SpreadOK()
{
   double spread = (SymbolInfoDouble(Symbol(), SYMBOL_ASK) - SymbolInfoDouble(Symbol(), SYMBOL_BID)) / _Point;
   return (spread <= MaxSpreadPoints);
}

//+------------------------------------------------------------------+
//| Trading Hours Filter                                             |
//+------------------------------------------------------------------+
bool TradingHoursOK()
{
   if(!UseTradingHours) return true;
   MqlDateTime tm;
   TimeToStruct(TimeCurrent(), tm);
   return (tm.hour >= StartHour && tm.hour <= EndHour);
}

//+------------------------------------------------------------------+
//| Daily Loss Protection                                            |
//+------------------------------------------------------------------+
bool DailyLossExceeded()
{
   double equity    = AccountInfoDouble(ACCOUNT_EQUITY);
   double loss      = StartDayEquity - equity;
   double lossPct   = (loss / StartDayEquity) * 100.0;
   return (lossPct >= MaxDailyLossPercent);
}

//+------------------------------------------------------------------+
//| Lot Size Calculation                                             |
//+------------------------------------------------------------------+
double CalculateLotSize()
{
   double minLot  = SymbolInfoDouble(Symbol(), SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(Symbol(), SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(Symbol(), SYMBOL_VOLUME_STEP);
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);

   // Safety: if balance too low to trade, return minimum lot
   if(balance < 10.0) return minLot;

   if(!UseRiskPercent) return minLot;

   double riskMoney = balance * RiskPercent / 100.0;
   double tickValue = SymbolInfoDouble(Symbol(), SYMBOL_TRADE_TICK_VALUE);

   if(tickValue <= 0) return minLot;

   double lot = riskMoney / (StopLossPoints * tickValue);

   // Round to lot step
   lot = MathFloor(lot / lotStep) * lotStep;
   lot = NormalizeDouble(lot, 2);

   // Clamp to broker limits
   if(lot < minLot) lot = minLot;
   if(lot > maxLot) lot = maxLot;

   // Final safety: check free margin can cover the trade
   double freeMargin = AccountInfoDouble(ACCOUNT_FREEMARGIN);
   double marginRequired = 0;
   if(!OrderCalcMargin(ORDER_TYPE_BUY, Symbol(), lot,
      SymbolInfoDouble(Symbol(), SYMBOL_ASK), marginRequired))
      return minLot;

   if(marginRequired > freeMargin) return minLot;

   return lot;
}

//+------------------------------------------------------------------+
//| Check Existing Position                                          |
//+------------------------------------------------------------------+
bool PositionExists()
{
   for(int i = 0; i < PositionsTotal(); i++)
   {
      if(PositionGetSymbol(i) == Symbol())
         if(PositionGetInteger(POSITION_MAGIC) == MagicNumber)
            return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Trailing Stop — FIXED VERSION                                    |
//| Key changes:                                                     |
//|  1. Checks broker minimum stop level before modifying            |
//|  2. Only modifies if move is significant (TrailingStepPoints)    |
//|  3. Silently skips if conditions not met (no error spam)         |
//+------------------------------------------------------------------+
void ManageTrailingStop()
{
   if(!UseTrailingStop) return;

   double minDist = GetMinStopDistance();  // broker min + buffer

   for(int i = 0; i < PositionsTotal(); i++)
   {
      if(PositionGetSymbol(i) != Symbol()) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;

      ulong  ticket  = PositionGetInteger(POSITION_TICKET);
      double sl      = PositionGetDouble(POSITION_SL);
      double tp      = PositionGetDouble(POSITION_TP);
      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);

      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
      {
         double bid   = SymbolInfoDouble(Symbol(), SYMBOL_BID);
         double newSL = NormalizeDouble(bid - TrailingStopPoints * _Point, _Digits);

         // FIX 1: New SL must be far enough from current bid (broker min distance)
         if(bid - newSL < minDist) continue;

         // FIX 2: New SL must actually be better than current SL
         if(newSL <= sl) continue;

         // FIX 3: Only move if step is meaningful (avoids micro-modifications)
         if(newSL - sl < TrailingStepPoints * _Point) continue;

         // FIX 4: Only trail once position is in profit
         if(bid <= openPrice) continue;

         trade.PositionModify(ticket, newSL, tp);
      }

      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_SELL)
      {
         double ask   = SymbolInfoDouble(Symbol(), SYMBOL_ASK);
         double newSL = NormalizeDouble(ask + TrailingStopPoints * _Point, _Digits);

         // FIX 1: New SL must be far enough from current ask (broker min distance)
         if(newSL - ask < minDist) continue;

         // FIX 2: New SL must actually be better (lower for sells)
         if(sl != 0 && newSL >= sl) continue;

         // FIX 3: Only move if step is meaningful
         if(sl != 0 && sl - newSL < TrailingStepPoints * _Point) continue;

         // FIX 4: Only trail once position is in profit
         if(ask >= openPrice) continue;

         trade.PositionModify(ticket, newSL, tp);
      }
   }
}

//+------------------------------------------------------------------+
//| Dashboard                                                        |
//+------------------------------------------------------------------+
void DrawDashboard(string status, string signal, string trend)
{
   double spread = (SymbolInfoDouble(Symbol(), SYMBOL_ASK) - SymbolInfoDouble(Symbol(), SYMBOL_BID)) / _Point;
   int tradesToday = CountTradesToday();
   double equity   = AccountInfoDouble(ACCOUNT_EQUITY);
   double balance  = AccountInfoDouble(ACCOUNT_BALANCE);
   double pnl      = equity - StartDayEquity;

   string pnlSign  = (pnl >= 0) ? "+" : "";

   string text =
      "================================\n"
      " BOSSFX SMA PRO v2 | MT5       \n"
      "================================\n"
      " Symbol  : " + Symbol() + "\n"
      " Spread  : " + DoubleToString(spread, 0) + " pts\n"
      " Risk    : " + DoubleToString(RiskPercent, 1) + "%\n"
      "--------------------------------\n"
      " Trades  : " + IntegerToString(tradesToday) + " / " + IntegerToString(MaxTradesPerDay) + "\n"
      " Day P&L : " + pnlSign + DoubleToString(pnl, 2) + "\n"
      " Max Loss: " + DoubleToString(MaxDailyLossPercent, 1) + "%\n"
      "--------------------------------\n"
      " Session : " + (TradingHoursOK() ? "✓ ACTIVE" : "✗ CLOSED") + "\n"
      " Trend   : " + trend + "\n"
      " Signal  : " + signal + "\n"
      "--------------------------------\n"
      " Status  : " + status + "\n"
      "================================";

   Comment(text);
}

//+------------------------------------------------------------------+
//| Expert Tick                                                      |
//+------------------------------------------------------------------+
void OnTick()
{
   // --- Day reset ---
   datetime today = iTime(Symbol(), PERIOD_D1, 0);
   if(today != CurrentDay)
   {
      CurrentDay     = today;
      StartDayEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   }

   // --- Guards ---
   if(DailyLossExceeded()) { DrawDashboard("DAILY LOSS LIMIT HIT", "-", "-"); return; }
   if(CountTradesToday() >= MaxTradesPerDay) { DrawDashboard("TRADE LIMIT REACHED", "-", "-"); return; }
   if(!SpreadOK())         { DrawDashboard("SPREAD TOO HIGH", "-", "-"); return; }
   if(!TradingHoursOK())   { DrawDashboard("OUTSIDE SESSION", "-", "-"); return; }

   // --- Trailing stop management ---
   ManageTrailingStop();

   // --- Read MA values ---
   double fastMA[2], slowMA[2];
   if(CopyBuffer(fastMAHandle, 0, 0, 2, fastMA) < 2) return;
   if(CopyBuffer(slowMAHandle, 0, 0, 2, slowMA) < 2) return;

   // --- Signals (crossover on closed candle [1], not current [0]) ---
   bool buySignal  = (fastMA[1] < slowMA[1]) && (fastMA[0] > slowMA[0]);
   bool sellSignal = (fastMA[1] > slowMA[1]) && (fastMA[0] < slowMA[0]);

   // --- Trend & display ---
   string trend  = (fastMA[0] > slowMA[0]) ? "BULLISH ▲" : (fastMA[0] < slowMA[0]) ? "BEARISH ▼" : "NEUTRAL";
   string signal = buySignal ? "BUY SIGNAL ▲" : sellSignal ? "SELL SIGNAL ▼" : "WAITING...";

   DrawDashboard("ACTIVE", signal, trend);

   // --- Skip if position already open ---
   if(PositionExists()) return;

   double lot = CalculateLotSize();
   double ask = SymbolInfoDouble(Symbol(), SYMBOL_ASK);
   double bid = SymbolInfoDouble(Symbol(), SYMBOL_BID);
   double minDist = GetMinStopDistance();

   // --- BUY ---
   if(buySignal)
   {
      double sl = NormalizeDouble(ask - StopLossPoints * _Point, _Digits);
      double tp = NormalizeDouble(ask + TakeProfitPoints * _Point, _Digits);

      // Validate SL distance before placing
      if(ask - sl >= minDist)
         trade.Buy(lot, NULL, ask, sl, tp);
      else
         Print("BossFx: Buy SL too close to market, skipping trade");
   }

   // --- SELL ---
   if(sellSignal)
   {
      double sl = NormalizeDouble(bid + StopLossPoints * _Point, _Digits);
      double tp = NormalizeDouble(bid - TakeProfitPoints * _Point, _Digits);

      // Validate SL distance before placing
      if(sl - bid >= minDist)
         trade.Sell(lot, NULL, bid, sl, tp);
      else
         Print("BossFx: Sell SL too close to market, skipping trade");
   }
}
