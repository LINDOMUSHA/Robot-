#property copyright "Apex Bot"
#property link      "https://example.com"
#property version   "2.00"
#property strict
#property description "Apex Bot - Advanced MQL5 Expert Advisor with 3 trading modes: SCALPER, SWING, and GRID. Manual mode switching with adaptive parameters."

#include <Trade\Trade.mqh>
CTrade trade;

// ==================== TRADING MODES ====================
enum ENUM_TRADING_MODE
{
   MODE_SCALPER = 0,  // Fast trades, tight stops, frequent entries
   MODE_SWING = 1,    // Medium-term trades, wider stops
   MODE_GRID = 2      // Grid trading strategy with multiple positions
};

input ENUM_TRADING_MODE TradingMode = MODE_SCALPER;  // Select trading mode

// ==================== COMMON PARAMETERS ====================
input double RiskPercent = 1.0;              // Risk per trade as a percentage of equity
input double MaxSpread = 20.0;               // Maximum allowed spread in points
input int MagicNumber = 20260603;            // Magic number: date format YYYYMMDD
input bool EnableDebugLogging = true;        // Enable detailed logging for debugging

// ==================== SCALPER MODE PARAMETERS ====================
input group "=== SCALPER MODE SETTINGS ==="
input int Scalper_FastEMA = 9;
input int Scalper_SlowEMA = 21;
input int Scalper_RSI_Period = 14;
input int Scalper_ATR_Period = 14;
input int Scalper_ADX_Period = 14;
input double Scalper_MinRiskReward = 1.2;   // Tight ratio for quick profits
input int Scalper_MaxPositions = 3;         // Allow multiple quick trades
input ENUM_TIMEFRAMES Scalper_SignalTimeframe = PERIOD_M15;
input ENUM_TIMEFRAMES Scalper_TrendTimeframe = PERIOD_M15;
input bool Scalper_UseTrailing = true;
input double Scalper_TrailingATRMultiplier = 0.8;
input int Scalper_MaxTradesPerHour = 10;    // Limit trades per hour
input double Scalper_MinProfitTarget = 5.0; // Minimum pips per trade

// ==================== SWING MODE PARAMETERS ====================
input group "=== SWING MODE SETTINGS ==="
input int Swing_FastEMA = 20;
input int Swing_SlowEMA = 50;
input int Swing_RSI_Period = 14;
input int Swing_ATR_Period = 14;
input int Swing_ADX_Period = 14;
input double Swing_MinRiskReward = 1.8;    // Higher ratio for swing trades
input int Swing_MaxPositions = 1;          // One trade at a time
input ENUM_TIMEFRAMES Swing_SignalTimeframe = PERIOD_H1;
input ENUM_TIMEFRAMES Swing_TrendTimeframe = PERIOD_H4;
input bool Swing_UseTrailing = true;
input double Swing_TrailingATRMultiplier = 1.3;
input int Swing_HoldHours = 24;            // Hold position up to 24 hours
input bool Swing_CloseAtDayEnd = false;    // Close trades at day end

// ==================== GRID MODE PARAMETERS ====================
input group "=== GRID MODE SETTINGS ==="
input int Grid_InitialGridLevels = 5;      // Number of grid levels
input double Grid_LevelSpacing = 50.0;     // Pips between grid levels
input double Grid_TakeProfit = 100.0;      // TP for entire grid in pips
input double Grid_RiskPerLevel = 0.5;      // Risk percentage per grid level
input int Grid_MaxGrids = 2;               // Maximum concurrent grids
input ENUM_TIMEFRAMES Grid_SignalTimeframe = PERIOD_H1;
input ENUM_TIMEFRAMES Grid_TrendTimeframe = PERIOD_D1;
input double Grid_MinTrendStrength = 20.0; // ADX threshold
input bool Grid_UseAveraging = true;       // Average down on additional levels
input double Grid_MinPriceDeviation = 0.5; // Minimum price move % to trigger grid

// ==================== GLOBAL VARIABLES ====================
double g_cachedATR = 0.0;
ulong g_lastATRCalcTime = 0;
datetime g_lastTradeTime = 0;
int g_tradesThisHour = 0;
datetime g_gridStartTime = 0;
double g_gridStartPrice = 0.0;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   // Display selected mode
   string modeNames[] = {"SCALPER", "SWING", "GRID"};
   DebugLog("ApexBot initialized in " + modeNames[TradingMode] + " mode");
   
   // Validate mode-specific parameters
   if(!ValidateModeParameters())
   {
      return(INIT_PARAMETERS_INCORRECT);
   }
   
   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(10);
   trade.SetTypeFilling(ORDER_FILLING_FOK);
   
   DebugLog("ApexBot initialized successfully");
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Validate mode-specific parameters                                |
//+------------------------------------------------------------------+
bool ValidateModeParameters()
{
   switch(TradingMode)
   {
      case MODE_SCALPER:
         if(Scalper_FastEMA >= Scalper_SlowEMA)
         {
            Alert("Error: Scalper_FastEMA must be less than Scalper_SlowEMA");
            return false;
         }
         if(Scalper_MinRiskReward <= 1.0)
         {
            Alert("Error: Scalper_MinRiskReward must be greater than 1.0");
            return false;
         }
         break;
         
      case MODE_SWING:
         if(Swing_FastEMA >= Swing_SlowEMA)
         {
            Alert("Error: Swing_FastEMA must be less than Swing_SlowEMA");
            return false;
         }
         if(Swing_MinRiskReward <= 1.0)
         {
            Alert("Error: Swing_MinRiskReward must be greater than 1.0");
            return false;
         }
         break;
         
      case MODE_GRID:
         if(Grid_InitialGridLevels < 2)
         {
            Alert("Error: Grid_InitialGridLevels must be at least 2");
            return false;
         }
         if(Grid_LevelSpacing <= 0.0)
         {
            Alert("Error: Grid_LevelSpacing must be greater than 0");
            return false;
         }
         break;
   }
   
   if(RiskPercent <= 0.0 || RiskPercent > 10.0)
   {
      Alert("Error: RiskPercent must be between 0 and 10");
      return false;
   }
   
   return true;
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

   // Always manage positions first
   ManagePositions();

   // Check spread only for new entries
   if(!CheckSpread())
   {
      return;
   }

   // Execute mode-specific logic
   switch(TradingMode)
   {
      case MODE_SCALPER:
         ExecuteScalperMode();
         break;
         
      case MODE_SWING:
         ExecuteSwingMode();
         break;
         
      case MODE_GRID:
         ExecuteGridMode();
         break;
   }
}

//+------------------------------------------------------------------+
//| SCALPER MODE EXECUTION                                           |
//+------------------------------------------------------------------+
void ExecuteScalperMode()
{
   // Check trade frequency limit
   if(!CheckScalperTradeFrequency())
   {
      return;
   }

   if(CountOpenPositions() >= Scalper_MaxPositions)
   {
      return;
   }

   int signal = 0;
   double stopLoss = 0.0;
   double takeProfit = 0.0;

   if(GetScalperSignal(signal, stopLoss, takeProfit))
   {
      OpenPosition(signal, stopLoss, takeProfit, MODE_SCALPER);
   }
}

//+------------------------------------------------------------------+
//| Check scalper trade frequency                                    |
//+------------------------------------------------------------------+
bool CheckScalperTradeFrequency()
{
   datetime currentTime = TimeCurrent();
   
   // Reset hourly counter if new hour
   static datetime lastHour = 0;
   if(Hour(currentTime) != Hour(lastHour))
   {
      g_tradesThisHour = 0;
      lastHour = currentTime;
   }
   
   if(g_tradesThisHour >= Scalper_MaxTradesPerHour)
   {
      DebugLog("Scalper trade limit reached this hour: " + IntegerToString(g_tradesThisHour));
      return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| Get scalper trade signal                                         |
//+------------------------------------------------------------------+
bool GetScalperSignal(int &signal, double &stopLoss, double &takeProfit)
{
   // Get EMA values
   double fastEMA = iMA(_Symbol, Scalper_TrendTimeframe, Scalper_FastEMA, 0, MODE_EMA, PRICE_CLOSE, 1);
   double slowEMA = iMA(_Symbol, Scalper_TrendTimeframe, Scalper_SlowEMA, 0, MODE_EMA, PRICE_CLOSE, 1);
   double fastEMA_prev = iMA(_Symbol, Scalper_TrendTimeframe, Scalper_FastEMA, 0, MODE_EMA, PRICE_CLOSE, 2);
   double slowEMA_prev = iMA(_Symbol, Scalper_TrendTimeframe, Scalper_SlowEMA, 0, MODE_EMA, PRICE_CLOSE, 2);

   if(fastEMA == EMPTY_VALUE || slowEMA == EMPTY_VALUE || 
      fastEMA_prev == EMPTY_VALUE || slowEMA_prev == EMPTY_VALUE)
   {
      return false;
   }

   // Get RSI, ADX, and ATR
   double rsi = iRSI(_Symbol, Scalper_SignalTimeframe, Scalper_RSI_Period, PRICE_CLOSE, 1);
   double adx = iADX(_Symbol, Scalper_SignalTimeframe, Scalper_ADX_Period, PRICE_CLOSE, MODE_MAIN, 1);
   double atr = GetCachedATR();
   
   if(rsi == EMPTY_VALUE || adx == EMPTY_VALUE || atr <= 0.0)
   {
      return false;
   }

   // Determine trend direction
   bool bullishTrend = fastEMA > slowEMA && fastEMA_prev > slowEMA_prev;
   bool bearishTrend = fastEMA < slowEMA && fastEMA_prev < slowEMA_prev;
   
   // Scalper uses tighter momentum bands
   bool momentumBuy = rsi > 45.0 && rsi <= 75.0;
   bool momentumSell = rsi >= 25.0 && rsi < 55.0;
   
   // Scalper requires faster confirmation (lower ADX threshold)
   bool fastConfirm = adx >= 10.0;

   if(!fastConfirm)
   {
      return false;
   }

   // Calculate stop loss and take profit - tighter for scalping
   double point = _Point;
   double stopPips = MathMax(atr * 0.8, Scalper_MinProfitTarget * point);
   stopLoss = stopPips;
   takeProfit = stopPips * Scalper_MinRiskReward;

   // Determine signal direction
   if(bullishTrend && momentumBuy)
   {
      signal = 1;
      DebugLog("[SCALPER] BUY signal | RSI: " + DoubleToString(rsi, 2) + " | ADX: " + DoubleToString(adx, 2));
      g_tradesThisHour++;
   }
   else if(bearishTrend && momentumSell)
   {
      signal = -1;
      DebugLog("[SCALPER] SELL signal | RSI: " + DoubleToString(rsi, 2) + " | ADX: " + DoubleToString(adx, 2));
      g_tradesThisHour++;
   }
   else
      return false;

   return true;
}

//+------------------------------------------------------------------+
//| SWING MODE EXECUTION                                             |
//+------------------------------------------------------------------+
void ExecuteSwingMode()
{
   // Swing mode: one trade at a time, hold longer
   if(CountOpenPositions() >= Swing_MaxPositions)
   {
      return;
   }

   int signal = 0;
   double stopLoss = 0.0;
   double takeProfit = 0.0;

   if(GetSwingSignal(signal, stopLoss, takeProfit))
   {
      OpenPosition(signal, stopLoss, takeProfit, MODE_SWING);
   }
}

//+------------------------------------------------------------------+
//| Get swing trade signal                                           |
//+------------------------------------------------------------------+
bool GetSwingSignal(int &signal, double &stopLoss, double &takeProfit)
{
   // Get EMA values
   double fastEMA = iMA(_Symbol, Swing_TrendTimeframe, Swing_FastEMA, 0, MODE_EMA, PRICE_CLOSE, 1);
   double slowEMA = iMA(_Symbol, Swing_TrendTimeframe, Swing_SlowEMA, 0, MODE_EMA, PRICE_CLOSE, 1);
   double fastEMA_prev = iMA(_Symbol, Swing_TrendTimeframe, Swing_FastEMA, 0, MODE_EMA, PRICE_CLOSE, 2);
   double slowEMA_prev = iMA(_Symbol, Swing_TrendTimeframe, Swing_SlowEMA, 0, MODE_EMA, PRICE_CLOSE, 2);

   if(fastEMA == EMPTY_VALUE || slowEMA == EMPTY_VALUE || 
      fastEMA_prev == EMPTY_VALUE || slowEMA_prev == EMPTY_VALUE)
   {
      return false;
   }

   // Get RSI, ADX, and ATR
   double rsi = iRSI(_Symbol, Swing_SignalTimeframe, Swing_RSI_Period, PRICE_CLOSE, 1);
   double adx = iADX(_Symbol, Swing_SignalTimeframe, Swing_ADX_Period, PRICE_CLOSE, MODE_MAIN, 1);
   double atr = GetCachedATR();
   
   if(rsi == EMPTY_VALUE || adx == EMPTY_VALUE || atr <= 0.0)
   {
      return false;
   }

   // Determine trend direction
   bool bullishTrend = fastEMA > slowEMA && fastEMA_prev > slowEMA_prev;
   bool bearishTrend = fastEMA < slowEMA && fastEMA_prev < slowEMA_prev;
   
   // Swing mode standard momentum bands
   bool momentumBuy = rsi > 50.0 && rsi <= 80.0;
   bool momentumSell = rsi >= 20.0 && rsi < 50.0;
   
   // Swing requires strong trend
   bool strongTrend = adx >= 18.0;

   if(!strongTrend)
   {
      DebugLog("[SWING] ADX too weak: " + DoubleToString(adx, 2));
      return false;
   }

   // Calculate stop loss and take profit - wider for swing
   double point = _Point;
   double stopPips = MathMax(atr * 1.1, 15 * point);
   stopLoss = stopPips;
   takeProfit = stopPips * Swing_MinRiskReward;

   // Determine signal direction
   if(bullishTrend && momentumBuy)
   {
      signal = 1;
      DebugLog("[SWING] BUY signal | RSI: " + DoubleToString(rsi, 2) + " | ADX: " + DoubleToString(adx, 2));
   }
   else if(bearishTrend && momentumSell)
   {
      signal = -1;
      DebugLog("[SWING] SELL signal | RSI: " + DoubleToString(rsi, 2) + " | ADX: " + DoubleToString(adx, 2));
   }
   else
      return false;

   return true;
}

//+------------------------------------------------------------------+
//| GRID MODE EXECUTION                                              |
//+------------------------------------------------------------------+
void ExecuteGridMode()
{
   // Grid mode: build grid based on trend confirmation
   if(CountGridPositions() >= Grid_MaxGrids)
   {
      return;
   }

   int signal = 0;
   double startPrice = 0.0;

   if(GetGridSignal(signal, startPrice))
   {
      BuildGrid(signal, startPrice);
   }
}

//+------------------------------------------------------------------+
//| Count grid positions (positions from same grid)                  |
//+------------------------------------------------------------------+
int CountGridPositions()
{
   int count = 0;
   datetime currentTime = TimeCurrent();
   
   // Count grids started within last 4 hours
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
   
   return count / Grid_InitialGridLevels; // Divide by levels to get actual grid count
}

//+------------------------------------------------------------------+
//| Get grid trade signal                                            |
//+------------------------------------------------------------------+
bool GetGridSignal(int &signal, double &startPrice)
{
   // Get trend confirmation
   double adx = iADX(_Symbol, Grid_TrendTimeframe, 14, PRICE_CLOSE, MODE_MAIN, 1);
   double fastEMA = iMA(_Symbol, Grid_TrendTimeframe, 20, 0, MODE_EMA, PRICE_CLOSE, 1);
   double slowEMA = iMA(_Symbol, Grid_TrendTimeframe, 50, 0, MODE_EMA, PRICE_CLOSE, 1);
   
   if(adx == EMPTY_VALUE || fastEMA == EMPTY_VALUE || slowEMA == EMPTY_VALUE)
   {
      return false;
   }

   if(adx < Grid_MinTrendStrength)
   {
      DebugLog("[GRID] Trend too weak: " + DoubleToString(adx, 2));
      return false;
   }

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   startPrice = (bid + ask) / 2.0;

   // Determine grid direction
   if(fastEMA > slowEMA)
   {
      signal = 1;  // Long grid
      DebugLog("[GRID] BUY grid initiated | ADX: " + DoubleToString(adx, 2));
   }
   else if(fastEMA < slowEMA)
   {
      signal = -1; // Short grid
      DebugLog("[GRID] SELL grid initiated | ADX: " + DoubleToString(adx, 2));
   }
   else
      return false;

   return true;
}

//+------------------------------------------------------------------+
//| Build grid at specified price                                    |
//+------------------------------------------------------------------+
void BuildGrid(int signal, double startPrice)
{
   double point = _Point;
   double levelSpacing = Grid_LevelSpacing * point;
   
   for(int level = 0; level < Grid_InitialGridLevels; level++)
   {
      double entryPrice = 0.0;
      double sl = 0.0;
      double tp = 0.0;

      if(signal == 1)  // Long grid
      {
         entryPrice = startPrice - (level * levelSpacing);
         sl = entryPrice - (Grid_LevelSpacing * 2.0 * point);
         tp = startPrice + (Grid_TakeProfit * point);
      }
      else  // Short grid
      {
         entryPrice = startPrice + (level * levelSpacing);
         sl = entryPrice + (Grid_LevelSpacing * 2.0 * point);
         tp = startPrice - (Grid_TakeProfit * point);
      }

      double lotSize = CalculateLotSize(Grid_LevelSpacing, Grid_RiskPerLevel);
      if(lotSize <= 0.0)
         continue;

      string orderType = (signal == 1) ? "BUY" : "SELL";
      DebugLog("[GRID] " + orderType + " Level " + IntegerToString(level + 1) + 
               " | Entry: " + DoubleToString(entryPrice, _Digits) + " | TP: " + DoubleToString(tp, _Digits));

      if(signal == 1)
      {
         trade.Buy(lotSize, _Symbol, entryPrice, sl, tp, "Apex Grid Long Level " + IntegerToString(level + 1));
      }
      else
      {
         trade.Sell(lotSize, _Symbol, entryPrice, sl, tp, "Apex Grid Short Level " + IntegerToString(level + 1));
      }
   }

   g_gridStartTime = TimeCurrent();
   g_gridStartPrice = startPrice;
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
   ENUM_TIMEFRAMES timeframe = PERIOD_H1;
   
   // Use appropriate timeframe for ATR based on mode
   if(TradingMode == MODE_SCALPER)
      timeframe = Scalper_SignalTimeframe;
   else if(TradingMode == MODE_SWING)
      timeframe = Swing_SignalTimeframe;
   else
      timeframe = Grid_SignalTimeframe;
   
   // Recalculate if more than 100ms has passed or first call
   if(currentTime - g_lastATRCalcTime > 100 || g_cachedATR <= 0.0)
   {
      g_cachedATR = iATR(_Symbol, timeframe, 14, 1);
      g_lastATRCalcTime = currentTime;
   }
   
   return g_cachedATR;
}

//+------------------------------------------------------------------+
//| Open a new position                                              |
//+------------------------------------------------------------------+
void OpenPosition(int signal, double stopLossPoints, double takeProfitPoints, int mode)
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

   double lotSize = CalculateLotSize(stopLossPoints, RiskPercent);
   if(lotSize <= 0.0)
   {
      DebugLog("Error: Invalid lot size calculated");
      return;
   }

   string modeNames[] = {"SCALPER", "SWING", "GRID"};
   string orderType = (signal == 1) ? "BUY" : "SELL";
   DebugLog("Opening " + modeNames[mode] + " " + orderType + " | Lots: " + DoubleToString(lotSize, 2));

   if(signal == 1)
   {
      trade.Buy(lotSize, _Symbol, price, sl, tp, "Apex Bot " + modeNames[mode] + " Long");
   }
   else
   {
      trade.Sell(lotSize, _Symbol, price, sl, tp, "Apex Bot " + modeNames[mode] + " Short");
   }
}

//+------------------------------------------------------------------+
//| Calculate lot size based on risk and account equity              |
//+------------------------------------------------------------------+
double CalculateLotSize(double stopLossPoints, double riskPercent = 0.0)
{
   if(riskPercent <= 0.0)
      riskPercent = RiskPercent;

   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskAmount = equity * riskPercent / 100.0;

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
   
   return NormalizeDouble(lots, 2);
}

//+------------------------------------------------------------------+
//| Manage open positions and apply mode-specific trailing stops     |
//+------------------------------------------------------------------+
void ManagePositions()
{
   bool useTrailing = false;
   double trailingMultiplier = 1.0;

   // Select trailing stop settings based on mode
   switch(TradingMode)
   {
      case MODE_SCALPER:
         useTrailing = Scalper_UseTrailing;
         trailingMultiplier = Scalper_TrailingATRMultiplier;
         break;
      case MODE_SWING:
         useTrailing = Swing_UseTrailing;
         trailingMultiplier = Swing_TrailingATRMultiplier;
         break;
      case MODE_GRID:
         useTrailing = false;  // Grid mode uses fixed stops
         break;
   }

   if(!useTrailing)
      return;
   
   double atr = GetCachedATR();
   if(atr <= 0.0)
      return;
   
   double trail = atr * trailingMultiplier;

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
