"""
Apex Bot - pure Python strategy engine without external requirements.
This module includes a complete backtester and signal generator using only the Python standard library.
"""

import csv
import math
import datetime
from collections import deque

class ApexBot:
    def __init__(self, risk_percent=1.0, min_rr=1.8, fast_ema=20, slow_ema=50, rsi_period=14, atr_period=14):
        self.risk_percent = risk_percent
        self.min_rr = min_rr
        self.fast_ema = fast_ema
        self.slow_ema = slow_ema
        self.rsi_period = rsi_period
        self.atr_period = atr_period
        self.prices = []
        self.highs = []
        self.lows = []
        self.closes = []
        self.position = None
        self.equity = 100000.0
        self.currency = 'USD'
        self.history = []

    def _ema(self, values, period):
        if len(values) < period:
            return None
        alpha = 2.0 / (period + 1)
        ema = values[0]
        for price in values[1:]:
            ema = (price - ema) * alpha + ema
        return ema

    def _rsi(self, closes):
        if len(closes) < self.rsi_period + 1:
            return None
        gains = 0.0
        losses = 0.0
        for i in range(-self.rsi_period, 0):
            change = closes[i] - closes[i - 1]
            if change > 0:
                gains += change
            else:
                losses -= change
        average_gain = gains / self.rsi_period
        average_loss = losses / self.rsi_period
        if average_loss == 0:
            return 100.0
        rs = average_gain / average_loss
        return 100.0 - (100.0 / (1.0 + rs))

    def _atr(self, highs, lows, closes):
        if len(closes) < self.atr_period + 1:
            return None
        trs = []
        for i in range(-self.atr_period, 0):
            high = highs[i]
            low = lows[i]
            prev_close = closes[i - 1]
            tr = max(high - low, abs(high - prev_close), abs(low - prev_close))
            trs.append(tr)
        return sum(trs) / len(trs)

    def _signal(self):
        if len(self.closes) < self.slow_ema + 2:
            return 0, None, None
        fast_ema = self._ema(self.closes[-self.fast_ema - 1 :], self.fast_ema)
        slow_ema = self._ema(self.closes[-self.slow_ema - 1 :], self.slow_ema)
        prev_fast = self._ema(self.closes[-self.fast_ema - 2 : -1], self.fast_ema)
        prev_slow = self._ema(self.closes[-self.slow_ema - 2 : -1], self.slow_ema)
        rsi = self._rsi(self.closes)
        atr = self._atr(self.highs, self.lows, self.closes)

        if atr is None or rsi is None or fast_ema is None or slow_ema is None:
            return 0, None, None

        bullish = fast_ema > slow_ema and prev_fast > prev_slow and rsi >= 50.0 and rsi <= 85.0
        bearish = fast_ema < slow_ema and prev_fast < prev_slow and rsi <= 50.0 and rsi >= 15.0
        stop = atr * 1.2
        target = stop * self.min_rr

        if bullish:
            return 1, stop, target
        if bearish:
            return -1, stop, target
        return 0, None, None

    def _risk_lots(self, stop, price):
        risk_amount = self.equity * self.risk_percent / 100.0
        if risk_amount <= 0 or stop <= 0:
            return 0.0
        lot_value = 100000.0
        quantity = risk_amount / (stop * lot_value / price)
        return max(0.01, round(quantity, 2))

    def update_tick(self, timestamp, high, low, close):
        self.highs.append(high)
        self.lows.append(low)
        self.closes.append(close)
        self.prices.append(close)

        if len(self.closes) < self.slow_ema + 2:
            return

        signal, stop, target = self._signal()
        if signal == 0:
            self._close_if_needed(close)
            return

        if self.position is None:
            self._open_position(signal, close, stop, target)
        else:
            self._manage_position(signal, close, stop, target)

    def _open_position(self, signal, price, stop, target):
        lots = self._risk_lots(stop, price)
        if lots <= 0:
            return
        direction = 'LONG' if signal == 1 else 'SHORT'
        sl = price - stop if signal == 1 else price + stop
        tp = price + target if signal == 1 else price - target
        self.position = {
            'direction': direction,
            'entry': price,
            'stop': sl,
            'target': tp,
            'lots': lots,
            'open_time': datetime.datetime.now(),
        }
        self.history.append(('OPEN', direction, price, sl, tp, lots))

    def _manage_position(self, signal, price, stop, target):
        pos = self.position
        if pos is None:
            return

        if pos['direction'] == 'LONG':
            if signal == -1:
                self._close_position(price)
                return
            if price > pos['entry'] + 2 * stop:
                pos['stop'] = max(pos['stop'], price - stop)
                pos['target'] = price + target
        else:
            if signal == 1:
                self._close_position(price)
                return
            if price < pos['entry'] - 2 * stop:
                pos['stop'] = min(pos['stop'], price + stop)
                pos['target'] = price - target

        if (pos['direction'] == 'LONG' and price <= pos['stop']) or (pos['direction'] == 'SHORT' and price >= pos['stop']):
            self._close_position(pos['stop'])
        elif (pos['direction'] == 'LONG' and price >= pos['target']) or (pos['direction'] == 'SHORT' and price <= pos['target']):
            self._close_position(pos['target'])

    def _close_position(self, price):
        pos = self.position
        if pos is None:
            return
        direction = pos['direction']
        pnl = (price - pos['entry']) * pos['lots'] * 100000.0 if direction == 'LONG' else (pos['entry'] - price) * pos['lots'] * 100000.0
        self.equity += pnl
        self.history.append(('CLOSE', direction, price, pnl, self.equity))
        self.position = None

    def _close_if_needed(self, price):
        if self.position is None:
            return
        pos = self.position
        if (pos['direction'] == 'LONG' and price <= pos['stop']) or (pos['direction'] == 'SHORT' and price >= pos['stop']):
            self._close_position(pos['stop'])

    def backtest_csv(self, filename):
        with open(filename, newline='') as csvfile:
            reader = csv.DictReader(csvfile)
            for row in reader:
                timestamp = datetime.datetime.fromisoformat(row['datetime'])
                high = float(row['high'])
                low = float(row['low'])
                close = float(row['close'])
                self.update_tick(timestamp, high, low, close)

    def report(self):
        print('Apex Bot Performance Report')
        print('Final equity:', round(self.equity, 2))
        print('Trades:', sum(1 for x in self.history if x[0] == 'CLOSE'))
        for event in self.history[-10:]:
            print(event)


if __name__ == '__main__':
    bot = ApexBot(risk_percent=1.0)
    try:
        bot.backtest_csv('sample_data.csv')
        bot.report()
    except FileNotFoundError:
        print('No sample_data.csv found. Place a CSV file with headers: datetime,high,low,close')
