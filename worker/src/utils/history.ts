import type { PriceHistoryPoint } from "../providers/types.js";
import { roundUsd } from "./classify.js";

const MAX_HISTORY_DAYS = 365;

export function todayIsoDate(now: Date = new Date()): string {
  return now.toISOString().slice(0, 10);
}

/**
 * Inserts or updates a daily snapshot for YYYY-MM-DD, deduplicating by date,
 * sorting chronologically ascending, and capping at 365 days.
 */
export function appendDailySnapshot(
  existing: PriceHistoryPoint[],
  date: string,
  marketPrice: number
): PriceHistoryPoint[] {
  if (!Number.isFinite(marketPrice) || marketPrice <= 0) {
    return [...existing].sort((a, b) => a.date.localeCompare(b.date));
  }
  const byDate = new Map<string, number>();
  for (const pt of existing) {
    if (pt.date && Number.isFinite(pt.marketPrice) && pt.marketPrice > 0) {
      byDate.set(pt.date, roundUsd(pt.marketPrice));
    }
  }
  byDate.set(date, roundUsd(marketPrice));

  const sorted = Array.from(byDate.entries())
    .sort((a, b) => a[0].localeCompare(b[0]))
    .map(([d, p]) => ({ date: d, marketPrice: p }));

  if (sorted.length > MAX_HISTORY_DAYS) {
    return sorted.slice(sorted.length - MAX_HISTORY_DAYS);
  }
  return sorted;
}

export interface DailyChangeResult {
  hasDailyChange: boolean;
  previousPrice: number | null;
  changeAmount: number | null;
  changePercent: number | null;
}

export function computeDailyChange(history: PriceHistoryPoint[]): DailyChangeResult {
  const sorted = [...history]
    .filter((p) => Number.isFinite(p.marketPrice) && p.marketPrice > 0)
    .sort((a, b) => a.date.localeCompare(b.date));

  if (sorted.length < 2) {
    return {
      hasDailyChange: false,
      previousPrice: null,
      changeAmount: null,
      changePercent: null
    };
  }

  const prev = sorted[sorted.length - 2].marketPrice;
  const latest = sorted[sorted.length - 1].marketPrice;
  const diff = roundUsd(latest - prev);
  const pct = prev > 0 ? Math.round(((latest - prev) / prev) * 10000) / 100 : null;

  return {
    hasDailyChange: true,
    previousPrice: prev,
    changeAmount: diff,
    changePercent: pct
  };
}
