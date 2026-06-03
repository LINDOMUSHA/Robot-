# Apex Bot

This repository contains the `ApexBot.mq5` Expert Advisor and a complementary Python strategy engine `apex_bot.py`.

## Files

- `ApexBot.mq5` - MQL5 Expert Advisor for MetaTrader 5 with a scalping strategy and advanced dashboard.
- `apex_bot.py` - Python backtester and strategy engine using only the standard library.
- `sample_data.csv` - Example CSV file for the Python bot.

## How to use

### MQL5 Expert Advisor

1. Copy `ApexBot.mq5` into your MetaTrader 5 `MQL5/Experts` folder.
2. Open MetaTrader 5 and refresh the Navigator or restart the terminal.
3. Attach `ApexBot` to an M1 or M5 chart.
4. Enable algorithmic trading and allow live trading.

### Python Backtester

1. Place `sample_data.csv` in the same folder as `apex_bot.py`.
2. Run the script with Python 3:

```bash
python3 apex_bot.py
```

3. Use a CSV file with headers: `datetime,high,low,close`.

## Notes

- The MQL5 EA is designed for scalping on low timeframes.
- The Python script uses only standard Python modules and requires no external packages.

## License

This project is released under the license in the `LICENSE` file.
