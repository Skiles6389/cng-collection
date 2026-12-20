export type ItemLanguage = "en" | "ja";
export type ItemCategory = "single" | "sealed";
export type SearchFilterType = "all" | "english" | "japanese" | "sealed";

export interface PriceVariant {
  name: string;
  marketPrice: number | null;
  lowPrice: number | null;
  midPrice: number | null;
  highPrice: number | null;
  currency: "USD";
}

export interface PriceHistoryPoint {
  date: string; // YYYY-MM-DD
  marketPrice: number;
}

export interface CatalogItem {
  id: string;
  name: string;
  setName: string;
  setCode: string;
  cardNumber: string | null;
  language: ItemLanguage;
  category: ItemCategory;
  imageUrl: string | null;
  marketPrice: number | null;
  variants: PriceVariant[];
  source: string;
  updatedAt: string;
  ebayQuery: string;
}

export interface CatalogItemDetail extends CatalogItem {
  rarity?: string | null;
  priceHistory: PriceHistoryPoint[];
}

export interface MoverItem extends CatalogItem {
  previousPrice: number | null;
  changeAmount: number | null;
  changePercent: number | null;
  hasDailyChange: boolean;
}

export interface MoversResponse {
  hasDailyChange: boolean;
  asOfDate: string;
  gainers: MoverItem[];
  losers: MoverItem[];
  trending: MoverItem[];
}

export interface WorkerEnv {
  PRICE_CACHE?: KVNamespace;
}

export interface SearchParams {
  query: string;
  type: SearchFilterType;
  limit: number;
}

/**
 * Drop-in pricing provider contract.
 * Swap FreeTcgProvider for JustTCGProvider or PokemonPriceTrackerProvider later
 * without changing any iOS client code.
 */
export interface PricingProvider {
  readonly name: string;
  search(params: SearchParams, env: WorkerEnv): Promise<CatalogItem[]>;
  getItem(id: string, env: WorkerEnv): Promise<CatalogItemDetail | null>;
  getMovers(env: WorkerEnv): Promise<MoversResponse>;
  refreshDailySnapshots(env: WorkerEnv): Promise<{ updatedItems: number; date: string }>;
}
