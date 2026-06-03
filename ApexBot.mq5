#property copyright "Apex Bot"
#property link      "https://example.com"
#property version   "1.01"
#property strict
#property description "Apex Bot - advanced MQL5 Expert Advisor with adaptive risk management and multi-indicator signal filtering. IMPROVED: Enhanced signal validation, error handling, and risk management."

#include <Trade\Trade.mqh>
CTrade trade;

input double RiskPercent = 1.0;              // Risk per trade as a percentage of equity
input double MaxSpread = 20.0;               // Maximum allowed spread in points
input int FastEMA = 20;
input int SlowEMA = 50;
input int RSI_Period = 14;
input int ATR_Period = 14;
input int ADX_Period = 14;
input double MinRiskReward = 1.8;
input int MaxPositions = 1;
input int MagicNumber = 20260603;            // Magic number: date format YYYYMMDD
input bool UseTrailing = true;               // Enable adaptive trailing stop
input double TrailingATRMultiplier = 1.3;
input ENUM_TIMEFRAMES SignalTimeframe = PERIOD_H1;
input ENUM_TIMEFRAMES TrendTimeframe = PERIOD_H4;
input bool EnableDebugLogging = true;        // Enable detailed logging for debugging

// Global variable to cache ATR to avoid recalculation
double g_cachedATR = 0.0;
ulong g_lastATRCalcTime = 0;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   // Validate input parameters
   if(FastEMA >= SlowEMA)
   {
      Alert("Error: FastEMA must be less than SlowEMA");
      return(INIT_PARAMETERS_INCORRECT);
   }
   
   if(MinRiskReward <= 1.0)
   {
      Alert("Error: MinRiskReward must be greater than 1.0");
      return(INIT_PARAMETERS_INCORRECT);
   }
   
   if(RiskPercent <= 0.0 || RiskPercent > 10.0)
   {
      Alert("Error: RiskPercent must be between 0 and 10");
      return(INIT_PARAMETERS_INCORRECT);
   }
   
   if(SignalTimeframe < TrendTimeframe)
   {
      Alert("Warning: SignalTimeframe should typically be >= TrendTimeframe for consistency");
   }
   
   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(10);
   trade.SetTypeFilling(ORDER_FILLING_FOK);
   
   DebugLog("ApexBot initialized successfully");
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   DebugLog("ApexBot deinitialized. Reason: " + IntegerToString(reason));
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   // Check basic trading conditions
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || 
      !TerminalInfoInteger(TERMINAL_CONNECTED) ||
      TerminalInfoInteger(TERMINAL_STOPPED))
   {
      return;
   }

   // Always manage positions first, regardless of spread
   ManagePositions();

   // Check spread only for new entries
   if(!CheckSpread())
   {
      return;
   }

   // If max positions reached, stop looking for new trades
   if(CountOpenPositions() >= MaxPositions)
   {
      return;
   }

   int signal = 0;
   double stopLoss = 0.0;
   double takeProfit = 0.0;

   if(GetTradeSignal(signal, stopLoss, takeProfit))
   {
      OpenPosition(signal, stopLoss, takeProfit);
   }
}

//+------------------------------------------------------------------+
//| Check current spread                                             |
//+------------------------------------------------------------------+
bool CheckSpread()
{
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   
   if(bid <= 0.0 || ask <= 0.0)
      return false;
   
   double spread = (ask - bid) / _Point;
   
   if(spread > MaxSpread)
   {
      DebugLog("Spread too wide: " + DoubleToString(spread, 2) + " points");
      return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| Count open positions for this symbol and magic number            |
//+------------------------------------------------------------------+
int CountOpenPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;

      if(PositionGetString(POSITION_SYMBOL) == _Symbol && 
         PositionGetInteger(POSITION_MAGIC) == MagicNumber)
      {
         count++;
      }
   }
   return count;
}

//+------------------------------------------------------------------+
//| Get and cache ATR value to avoid duplicate calculations          |
//+------------------------------------------------------------------+
double GetCachedATR()
{
   ulong currentTime = GetTickCount64();
   
   // Recalculate if more than 100ms has passed or first call
   if(currentTime - g_lastATRCalcTime > 100 || g_cachedATR <= 0.0)
   {
      g_cachedATR = iATR(_Symbol, SignalTimeframe, ATR_Period, 1);
      g_lastATRCalcTime = currentTime;
   }
   
   return g_cachedATR;
}

//+------------------------------------------------------------------+
//| Compute trade signal using trend and momentum filters            |
//+------------------------------------------------------------------+
bool GetTradeSignal(int &signal, double &stopLoss, double &takeProfit)
{
   // Get EMA values
   double fastEMA = iMA(_Symbol, TrendTimeframe, FastEMA, 0, MODE_EMA, PRICE_CLOSE, 1);
   double slowEMA = iMA(_Symbol, TrendTimeframe, SlowEMA, 0, MODE_EMA, PRICE_CLOSE, 1);
   double fastEMA_prev = iMA(_Symbol, TrendTimeframe, FastEMA, 0, MODE_EMA, PRICE_CLOSE, 2);
   double slowEMA_prev = iMA(_Symbol, TrendTimeframe, SlowEMA, 0, MODE_EMA, PRICE_CLOSE, 2);

   // Validate EMA calculations
   if(fastEMA == EMPTY_VALUE || slowEMA == EMPTY_VALUE || 
      fastEMA_prev == EMPTY_VALUE || slowEMA_prev == EMPTY_VALUE)
   {
      DebugLog("Warning: EMA calculation failed");
      return false;
   }

   // Get RSI, ADX, and ATR
   double rsi = iRSI(_Symbol, SignalTimeframe, RSI_Period, PRICE_CLOSE, 1);
   double adx = iADX(_Symbol, SignalTimeframe, ADX_Period, PRICE_CLOSE, MODE_MAIN, 1);
   double atr = GetCachedATR();
   
   // Validate indicator calculations
   if(rsi == EMPTY_VALUE)
   {
      DebugLog("Warning: RSI calculation failed");
      return false;
   }
   
   if(adx == EMPTY_VALUE)
   {
      DebugLog("Warning: ADX calculation failed");
      return false;
   }
   
   if(atr <= 0.0)
   {
      DebugLog("Warning: ATR is invalid or not yet calculated");
      return false;
   }

   // Determine trend direction
   bool bullishTrend = fastEMA > slowEMA && fastEMA_prev > slowEMA_prev;
   bool bearishTrend = fastEMA < slowEMA && fastEMA_prev < slowEMA_prev;
   
   // FIXED: Corrected momentum filters to eliminate overlap at RSI=50
   bool momentumBuy = rsi > 50.0 && rsi <= 80.0;    // Strictly above 50
   bool momentumSell = rsi >= 20.0 && rsi < 50.0;   // Strictly below 50
   
   // Check trend strength
   bool strongTrend = adx >= 18.0;

   if(!strongTrend)
   {
      DebugLog("ADX too weak: " + DoubleToString(adx, 2));
      return false;
   }

   // Calculate stop loss and take profit
   double point = _Point;
   double stopPips = MathMax(atr * 1.1, 15 * point);
   stopLoss = stopPips;
   takeProfit = stopPips * MinRiskReward;

   // Determine signal direction
   if(bullishTrend && momentumBuy)
   {
      signal = 1;
      DebugLog("BUY signal generated | RSI: " + DoubleToString(rsi, 2) + 
               " | ADX: " + DoubleToString(adx, 2) + " | ATR: " + DoubleToString(atr, 5));
   }
   else if(bearishTrend && momentumSell)
   {
      signal = -1;
      DebugLog("SELL signal generated | RSI: " + DoubleToString(rsi, 2) + 
               " | ADX: " + DoubleToString(adx, 2) + " | ATR: " + DoubleToString(atr, 5));
   }
   else
      return false;

   return true;
}

//+------------------------------------------------------------------+
//| Open a new position                                              |
//+------------------------------------------------------------------+
void OpenPosition(int signal, double stopLossPoints, double takeProfitPoints)
{
   double price = 0.0;
   double sl = 0.0;
   double tp = 0.0;

   if(signal == 1)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(price <= 0.0)
      {
         DebugLog("Error: Invalid ASK price for BUY order");
         return;
      }
      sl = NormalizeDouble(price - stopLossPoints, _Digits);
      tp = NormalizeDouble(price + takeProfitPoints, _Digits);
   }
   else if(signal == -1)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(price <= 0.0)
      {
         DebugLog("Error: Invalid BID price for SELL order");
         return;
      }
      sl = NormalizeDouble(price + stopLossPoints, _Digits);
      tp = NormalizeDouble(price - takeProfitPoints, _Digits);
   }
   else
      return;

   double lotSize = CalculateLotSize(stopLossPoints);
   if(lotSize <= 0.0)
   {
      DebugLog("Error: Invalid lot size calculated");
      return;
   }

   string orderType = (signal == 1) ? "BUY" : "SELL";
   DebugLog("Attempting to open " + orderType + " | Lots: " + DoubleToString(lotSize, 2) + 
            " | Price: " + DoubleToString(price, _Digits) + " | SL: " + DoubleToString(sl, _Digits) + 
            " | TP: " + DoubleToString(tp, _Digits));

   if(signal == 1)
   {
      if(!trade.Buy(lotSize, _Symbol, price, sl, tp, "Apex Bot Long"))
      {
         DebugLog("BUY order failed: " + trade.ResultRetcodeDescription());
      }
      else
      {
         DebugLog("BUY order successful | Ticket: " + IntegerToString(trade.ResultOrder()));
      }
   }
   else
   {
      if(!trade.Sell(lotSize, _Symbol, price, sl, tp, "Apex Bot Short"))
      {
         DebugLog("SELL order failed: " + trade.ResultRetcodeDescription());
      }
      else
      {
         DebugLog("SELL order successful | Ticket: " + IntegerToString(trade.ResultOrder()));
      }
   }
}

//+------------------------------------------------------------------+
//| Calculate lot size based on risk and account equity              |
//+------------------------------------------------------------------+
double CalculateLotSize(double stopLossPoints)
{
   // Use equity instead of balance for dynamic risk adjustment
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskAmount = equity * RiskPercent / 100.0;

   double tickValue = 0.0;
   double contractSize = 0.0;
   
   if(!SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE, tickValue))
   {
      DebugLog("Error: Could not get SYMBOL_TRADE_TICK_VALUE");
      return 0.0;
   }
   
   if(!SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE, contractSize))
   {
      contractSize = 1.0;
   }

   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0.0)
   {
      DebugLog("Error: Invalid tick size");
      return 0.0;
   }
   
   double valuePerPoint = tickValue / tickSize;
   if(valuePerPoint <= 0.0 || stopLossPoints <= 0.0)
   {
      DebugLog("Error: Invalid value per point or stop loss");
      return 0.0;
   }

   double lots = riskAmount / (stopLossPoints * valuePerPoint);
   
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   // Constrain lot size to acceptable range
   lots = MathMax(lots, minLot);
   lots = MathMin(lots, maxLot);
   lots = MathFloor(lots / lotStep) * lotStep;
   
   DebugLog("Lot size calculation | Risk Amount: " + DoubleToString(riskAmount, 2) + 
            " | Calculated Lots: " + DoubleToString(lots, 2));
   
   return NormalizeDouble(lots, 2);
}

//+------------------------------------------------------------------+
//| Manage open positions and apply adaptive trailing stop           |
//+------------------------------------------------------------------+
void ManagePositions()
{
   if(!UseTrailing)
      return;
   
   double atr = GetCachedATR();
   if(atr <= 0.0)
      return;
   
   double trail = atr * TrailingATRMultiplier;

   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;

      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber)
         continue;

      int type = (int)PositionGetInteger(POSITION_TYPE);
      double currentPrice = (type == POSITION_TYPE_BUY) ? 
                            SymbolInfoDouble(_Symbol, SYMBOL_BID) : 
                            SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double openProfit = PositionGetDouble(POSITION_PROFIT);
      double newStop = 0.0;

      // Only trail when position is profitable
      if(openProfit <= 0)
         continue;

      if(type == POSITION_TYPE_BUY)
      {
         newStop = NormalizeDouble(currentPrice - trail, _Digits);
         double currentSL = PositionGetDouble(POSITION_SL);
         
         if(currentSL < newStop)
         {
            double tp = PositionGetDouble(POSITION_TP);
            if(trade.PositionModify(ticket, newStop, tp))
            {
               DebugLog("BUY position modified | Ticket: " + IntegerToString((int)ticket) + 
                        " | New SL: " + DoubleToString(newStop, _Digits));
            }
            else
            {
               DebugLog("Error modifying BUY position: " + trade.ResultRetcodeDescription());
            }
         }
      }
      else if(type == POSITION_TYPE_SELL)
      {
         newStop = NormalizeDouble(currentPrice + trail, _Digits);
         double currentSL = PositionGetDouble(POSITION_SL);
         
         if(currentSL == 0.0 || currentSL > newStop)
         {
            double tp = PositionGetDouble(POSITION_TP);
            if(trade.PositionModify(ticket, newStop, tp))
            {
               DebugLog("SELL position modified | Ticket: " + IntegerToString((int)ticket) + 
                        " | New SL: " + DoubleToString(newStop, _Digits));
            }
            else
            {
               DebugLog("Error modifying SELL position: " + trade.ResultRetcodeDescription());
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Debug logging function                                           |
//+------------------------------------------------------------------+
void DebugLog(string message)
{
   if(EnableDebugLogging)
   {
      Print("[ApexBot] " + message);
   }
}
