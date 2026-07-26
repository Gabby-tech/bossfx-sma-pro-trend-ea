# BossFx SMA Pro Trend EA

An automated trading system (Expert Advisor) for MetaTrader 5, written in MQL5. It trades simple-moving-average crossovers — but the interesting engineering is everything wrapped around the signal: layered risk controls designed so that no single bad day, bad spread, or broker quirk can do outsized damage.

**Live on the [MQL5 Market](https://www.mql5.com/en/market/product/174970)** · Research sibling: the [Python backtesting framework](https://github.com/Boss-fx/bossfx-sma-bot_) · Part of [BossFx](https://github.com/Boss-fx)

> Markets punish bugs with real money. This codebase treats risk management as the primary feature and the entry signal as almost incidental — which is the correct priority order for automated trading.

## Strategy

- **Signal:** fast SMA (default 10) crossing the slow SMA (default 30), long on bullish cross, short on bearish cross. MA method and applied price are configurable inputs.
- **One position at a time** per symbol, isolated by magic number so the EA never touches trades it didn't open.

## How a bar is processed

Every risk gate runs *before* the signal is even considered — the entry is the last thing that matters, not the first.

```mermaid
flowchart TD
    BAR["New bar"] --> SES{"Session + spread<br/>filters pass?"}
    SES -- no --> SKIP["No new trade"]
    SES -- yes --> CB{"Daily-loss + max-trades<br/>circuit breaker OK?"}
    CB -- no --> SKIP
    CB -- yes --> X{"SMA crossover?"}
    X -- no --> MANAGE["Manage open position<br/>(trailing stop, in profit only)"]
    X -- yes --> SIZE["Percent-risk sizing →<br/>margin check → broker stop-level validation"]
    SIZE --> ORD["Place order<br/>(one position/symbol, by magic number)"]
```

## Risk management (the actual point of this project)

| Control | Default | What it prevents |
|---|---|---|
| Percent-risk position sizing | 1% per trade | Fixed-lot sizing blowing up small accounts |
| Margin verification (`OrderCalcMargin`) | always on | Orders the account can't actually afford |
| Daily loss circuit-breaker | 5% of day-start equity | A losing day becoming a losing account |
| Max trades per day | 3 | Overtrading in choppy conditions |
| Spread filter | ≤ 30 points | Entering during news spikes / illiquid hours |
| Session filter | 07:00–20:00 | Trading dead or erratic sessions |
| Broker stop-level validation | broker min + 10pt buffer | `Invalid stops` rejections across brokers |
| Trailing stop with step threshold | 500pt trail, 10pt step | SL-modification spam and micro-updates; only trails in profit |

Lot size is derived from account balance × risk % against the stop distance, floored to the broker's lot step and clamped to min/max volume — then double-checked against free margin before any order is sent.

## Testing methodology

Validated in the MT5 Strategy Tester across instruments and timeframes rather than curve-fit to one chart:

| Test | Trades generated |
|---|---|
| EURUSD H1 | 52 |
| GBPUSD M30 | 116 |
| XAUUSD D1 | 12 |
| EURUSD M1 | 0 — correctly filtered out (spread/session guards) |

The M1 result is deliberate: on a timeframe where spread dominates the edge, the filters keep the system out of the market entirely. A system that knows when *not* to trade is the harder half of the problem.

## Installation

1. Copy `BossFx_SMA_Pro_Trend_EA_v2.mq5` into your MT5 data folder under `MQL5/Experts/`.
2. Compile in MetaEditor (F7).
3. Attach to a chart; review every input before enabling live trading.
4. Test on a demo account first. Always.

## Known limitations / v3 roadmap

- **Signal evaluation runs on the forming candle.** The code comments intend closed-candle crossovers, but `CopyBuffer(handle, 0, 0, 2, …)` with default (non-series) ordering makes index `[0]` the older bar — so in practice the cross is detected using the still-forming bar and can trigger intra-bar. The single-position guard bounds the impact, but v3 will copy from bar 1 (closed candles only) for strictly non-repainting signals.
- Session filter uses server time with no day-of-week handling.
- No news filter; the spread guard is a proxy, not a replacement.

## Disclaimer

This software is published for educational and portfolio purposes. Automated trading involves substantial risk of loss. Nothing here is financial advice; past backtest behavior does not predict future results. Use on a live account entirely at your own risk.

## License

MIT — see [LICENSE](LICENSE).

---

Built by [Timilehin Shobande](https://github.com/Gabby-tech) — software engineer & founder, [BossFx](https://bossfxcademy.com).
