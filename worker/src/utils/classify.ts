import type { ItemCategory, ItemLanguage, PriceVariant } from "../providers/types.js";

const SEALED_PATTERNS: RegExp[] = [
  /\bbooster\s+box\b/i,
  /\bbooster\s+pack\b/i,
  /\bbooster\s+bundle\b/i,
  /\belite\s+trainer\s+box\b/i,
  /\betb\b/i,
  /\bblister\b/i,
  /\bcollection\s+box\b/i,
  /\bpremium\s+collection\b/i,
  /\bultra[- ]premium\b/i,
  /\bmini\s+tin\b/i,
  /\btin\b/i,
  /\bbuild\s*&\s*battle\b/i,
  /\bstadium\b/i,
  /\bcase\b/i,
  /\bdisplay\b/i,
  /\btheme\s+deck\b/i,
  /\bbattle\s+deck\b/i,
  /\bleague\s+battle\b/i,
  /\bstarter\s+deck\b/i,
  /\bsealed\b/i,
  /\b3[- ]pack\b/i,
  /\bsleeved\s+booster\b/i,
  /\bchecklane\b/i,
  /\bpokeball\s+tin\b/i,
  /\bpok[eé]\s*ball\s+tin\b/i
];

export function classifyCategory(
  name: string,
  extendedData?: Array<{ name?: string; value?: string }>
): ItemCategory {
  if (extendedData?.some((entry) => entry.name?.toLowerCase() === "number" && entry.value?.trim())) {
    return "single";
  }
  for (const pattern of SEALED_PATTERNS) {
    if (pattern.test(name)) {
      return "sealed";
    }
  }
  return "single";
}

export function detectLanguageFromCategoryId(tcgplayerCategoryId: number): ItemLanguage {
  return tcgplayerCategoryId === 85 ? "ja" : "en";
}

export function extractCardNumber(
  name: string,
  extendedData?: Array<{ name?: string; value?: string }>
): string | null {
  const fromExt = extendedData?.find((e) => e.name?.toLowerCase() === "number")?.value?.trim();
  if (fromExt) return fromExt;

  const match = name.match(/\b([A-Za-z]{0,4}\d{1,4}\/\d{1,4}|[A-Za-z]{1,4}\d{2,4})\b/);
  return match ? match[1] : null;
}

export function pickPrimaryMarketPrice(variants: PriceVariant[]): number | null {
  const priced = variants
    .map((v) => v.marketPrice ?? v.midPrice ?? v.lowPrice)
    .filter((p): p is number => typeof p === "number" && Number.isFinite(p) && p > 0);
  if (priced.length === 0) return null;
  // Prefer holofoil / normal variant if available, else first priced variant
  const preferred = variants.find(
    (v) =>
      /holofoil|normal|unlimited/i.test(v.name) &&
      typeof (v.marketPrice ?? v.midPrice) === "number"
  );
  if (preferred) {
    return roundUsd(preferred.marketPrice ?? preferred.midPrice ?? priced[0]);
  }
  return roundUsd(priced[0]);
}

export function roundUsd(value: number): number {
  return Math.round(value * 100) / 100;
}

export function parseNullablePrice(value: unknown): number | null {
  if (typeof value !== "number" || !Number.isFinite(value) || value <= 0) {
    return null;
  }
  return roundUsd(value);
}
