#property copyright "Apex Bot"
#property link      "https://example.com"
#property version   "1.00"
#property strict
#property description "Apex Bot - advanced MQL5 Expert Advisor with adaptive risk management and multi-indicator signal filtering."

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
   
   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(10);
   trade.SetTypeFilling(ORDER_FILLING_FOK);
   
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   if(!IsTradingAllowed() || !TerminalInfoInteger(TERMINAL_CONNECTED) || TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) == 0)
      return;

   if(!CheckSpread())
      return;

   ManagePositions();

   if(CountOpenPositions() >= MaxPositions)
      return;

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
      return(false);
   
   double spread = (ask - bid) / _Point;
   return(spread <= MaxSpread);
}

//+------------------------------------------------------------------+
//| Count open positions for this symbol and magic number            |
//+------------------------------------------------------------------+
int CountOpenPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      if(PositionGetTicket(i) > 0)
      {
         if(PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == MagicNumber)
            count++;
      }
   }
   return(count);
}

//+------------------------------------------------------------------+
//| Compute trade signal using trend and momentum filters            |
//+------------------------------------------------------------------+
bool GetTradeSignal(int &signal, double &stopLoss, double &takeProfit)
{
   double fastEMA = iMA(_Symbol, TrendTimeframe, FastEMA, 0, MODE_EMA, PRICE_CLOSE, 1);
   double slowEMA = iMA(_Symbol, TrendTimeframe, SlowEMA, 0, MODE_EMA, PRICE_CLOSE, 1);
   double fastEMA_prev = iMA(_Symbol, TrendTimeframe, FastEMA, 0, MODE_EMA, PRICE_CLOSE, 2);
   double slowEMA_prev = iMA(_Symbol, TrendTimeframe, SlowEMA, 0, MODE_EMA, PRICE_CLOSE, 2);

   double rsi = iRSI(_Symbol, SignalTimeframe, RSI_Period, PRICE_CLOSE, 1);
   double adx = iADX(_Symbol, SignalTimeframe, ADX_Period, PRICE_CLOSE, MODE_MAIN, 1);
   double atr = iATR(_Symbol, SignalTimeframe, ATR_Period, 1);
   
   if(atr <= 0.0 || fastEMA <= 0.0 || slowEMA <= 0.0 || rsi < 0.0 || adx < 0.0)
      return false;

   bool bullishTrend = fastEMA > slowEMA && fastEMA_prev > slowEMA_prev;
   bool bearishTrend = fastEMA < slowEMA && fastEMA_prev < slowEMA_prev;
   bool momentumBuy = rsi >= 50.0 && rsi <= 80.0;
   bool momentumSell = rsi >= 20.0 && rsi <= 50.0;
   bool strongTrend = adx >= 18.0;

   if(!strongTrend)
      return false;

   double point = _Point;
   double stopPips = MathMax(atr * 1.1, 15 * point);
   stopLoss = stopPips;
   takeProfit = stopPips * MinRiskReward;

   if(bullishTrend && momentumBuy)
      signal = 1;
   else if(bearishTrend && momentumSell)
      signal = -1;
   else
      return false;

   return(true);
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
         return;
      sl = NormalizeDouble(price - stopLossPoints, _Digits);
      tp = NormalizeDouble(price + takeProfitPoints, _Digits);
   }
   else if(signal == -1)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(price <= 0.0)
         return;
      sl = NormalizeDouble(price + stopLossPoints, _Digits);
      tp = NormalizeDouble(price - takeProfitPoints, _Digits);
   }
   else
      return;

   double lotSize = CalculateLotSize(stopLossPoints);
   if(lotSize <= 0.0)
      return;

   if(signal == 1)
      trade.Buy(lotSize, _Symbol, price, sl, tp, "Apex Bot Long");
   else
      trade.Sell(lotSize, _Symbol, price, sl, tp, "Apex Bot Short");
}

//+------------------------------------------------------------------+
//| Calculate lot size based on risk and account equity              |
//+------------------------------------------------------------------+
double CalculateLotSize(double stopLossPoints)
{
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double riskAmount = balance * RiskPercent / 100.0;

   double tickValue = 0.0;
   double contractSize = 0.0;
   if(!SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE, tickValue))
      return(0.0);
   if(!SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE, contractSize))
      contractSize = 1.0;

   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double valuePerPoint = tickValue / tickSize;
   if(valuePerPoint <= 0.0 || stopLossPoints <= 0.0)
      return(0.0);

   double lots = riskAmount / (stopLossPoints * valuePerPoint);
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   lots = MathMax(lots, minLot);
   lots = MathMin(lots, maxLot);
   lots = MathFloor(lots / lotStep) * lotStep;
   return NormalizeDouble(lots, 2);
}

//+------------------------------------------------------------------+
//| Manage open positions and apply adaptive trailing stop           |
//+------------------------------------------------------------------+
void ManagePositions()
{
   if(!UseTrailing)
      return;
   
   double atr = iATR(_Symbol, SignalTimeframe, ATR_Period, 1);
   if(atr <= 0.0)
      return;
   
   double trail = atr * TrailingATRMultiplier;

   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      if(!PositionGetTicket(i))
         continue;

      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber)
         continue;

      ulong ticket = PositionGetInteger(POSITION_TICKET);
      int type = (int)PositionGetInteger(POSITION_TYPE);
      double currentPrice = (type == POSITION_TYPE_BUY ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK));
      double openProfit = PositionGetDouble(POSITION_PROFIT);
      double newStop = 0.0;

      if(openProfit <= 0)
         continue;

      if(type == POSITION_TYPE_BUY)
      {
         newStop = NormalizeDouble(currentPrice - trail, _Digits);
         double currentSL = PositionGetDouble(POSITION_SL);
         if(currentSL < newStop)
            trade.PositionModify(ticket, newStop, PositionGetDouble(POSITION_TP));
      }
      else if(type == POSITION_TYPE_SELL)
      {
         newStop = NormalizeDouble(currentPrice + trail, _Digits);
         double currentSL = PositionGetDouble(POSITION_SL);
         if(currentSL == 0.0 || currentSL > newStop)
            trade.PositionModify(ticket, newStop, PositionGetDouble(POSITION_TP));
      }
   }
}

//+------------------------------------------------------------------+
//| Check whether the terminal is allowed to trade                    |
//+------------------------------------------------------------------+
bool IsTradingAllowed()
{
   return(TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) && !TerminalInfoInteger(TERMINAL_STOPPED));
}
