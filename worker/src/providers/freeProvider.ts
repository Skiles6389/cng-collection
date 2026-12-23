import type {
  CatalogItem,
  CatalogItemDetail,
  ItemCategory,
  ItemLanguage,
  MoverItem,
  MoversResponse,
  PriceHistoryPoint,
  PriceVariant,
  PricingProvider,
  SearchFilterType,
  SearchParams,
  WorkerEnv
} from "./types.js";
import {
  classifyCategory,
  detectLanguageFromCategoryId,
  extractCardNumber,
  parseNullablePrice,
  pickPrimaryMarketPrice
} from "../utils/classify.js";
import { buildEbayQuery } from "../utils/ebay.js";
import {
  isPocketCatalogItem,
  nameMatches,
  normalizeLocalId,
  parseSearchQuery,
  type ParsedSearchQuery
} from "../utils/searchQuery.js";
import { appendDailySnapshot, computeDailyChange, todayIsoDate } from "../utils/history.js";

const TCGDEX_BASE = "https://api.tcgdex.net/v2";
const TCGCSV_BASE = "https://tcgcsv.com/tcgplayer";

const TCGCSV_CATEGORY_EN = 3;
const TCGCSV_CATEGORY_JA = 85;

// Popular Pokémon English & Japanese group IDs on tcgplayer/tcgcsv for fast indexed search & daily movers
const FEATURED_EN_GROUPS = [
  { groupId: 23237, name: "Scarlet & Violet: 151", code: "MEW" },
  { groupId: 23821, name: "Prismatic Evolutions", code: "PRE" },
  { groupId: 23651, name: "Surging Sparks", code: "SSP" },
  { groupId: 2848, name: "Evolving Skies", code: "EVS" },
  { groupId: 22873, name: "Crown Zenith", code: "CRZ" }
];

const FEATURED_JA_GROUPS = [
  { groupId: 23175, name: "Pokemon Card 151 (JP)", code: "SV2a" },
  { groupId: 23845, name: "Terastal Festival ex (JP)", code: "SV8a" }
];

interface TcgCsvProduct {
  productId: number;
  name: string;
  cleanName?: string;
  imageUrl?: string;
  groupId: number;
  extendedData?: Array<{ name?: string; value?: string }>;
}

interface TcgCsvPrice {
  productId: number;
  lowPrice?: number | null;
  midPrice?: number | null;
  highPrice?: number | null;
  marketPrice?: number | null;
  subTypeName?: string;
}

interface TcgDexCardBrief {
  id: string;
  localId?: string;
  name: string;
  image?: string;
}

interface TcgDexCardDetail extends TcgDexCardBrief {
  rarity?: string;
  set?: {
    id?: string;
    name?: string;
  };
}

export type FetchLike = (input: RequestInfo | URL, init?: RequestInit) => Promise<Response>;

export function normalizeTcgCsvItem(
  product: TcgCsvProduct,
  prices: TcgCsvPrice[],
  categoryId: number,
  groupName: string,
  groupCode: string,
  updatedAt: string
): CatalogItem {
  const language: ItemLanguage = detectLanguageFromCategoryId(categoryId);
  const category: ItemCategory = classifyCategory(product.name, product.extendedData);
  const cardNumber = category === "single" ? extractCardNumber(product.name, product.extendedData) : null;

  const variants: PriceVariant[] = prices.map((p) => ({
    name: p.subTypeName?.trim() || "Normal",
    marketPrice: parseNullablePrice(p.marketPrice),
    lowPrice: parseNullablePrice(p.lowPrice),
    midPrice: parseNullablePrice(p.midPrice),
    highPrice: parseNullablePrice(p.highPrice),
    currency: "USD"
  }));

  const marketPrice = pickPrimaryMarketPrice(variants);
  const id = `tcgcsv-${categoryId}-${product.groupId}-${product.productId}`;

  return {
    id,
    name: product.cleanName?.trim() || product.name.trim(),
    setName: groupName,
    setCode: groupCode,
    cardNumber,
    language,
    category,
    imageUrl: product.imageUrl || null,
    marketPrice,
    variants,
    source: "tcgcsv",
    updatedAt,
    ebayQuery: buildEbayQuery({
      name: product.cleanName?.trim() || product.name.trim(),
      setName: groupName,
      cardNumber,
      language,
      category
    })
  };
}

export function normalizeTcgDexBrief(
  card: TcgDexCardBrief,
  language: ItemLanguage,
  updatedAt: string
): CatalogItem {
  const [setCode = ""] = card.id.split("-");
  const imageUrl = card.image ? `${card.image}/high.webp` : null;
  return {
    id: `tcgdex-${language}-${card.id}`,
    name: card.name,
    setName: setCode.toUpperCase(),
    setCode: setCode.toUpperCase(),
    cardNumber: card.localId || null,
    language,
    category: "single",
    imageUrl,
    marketPrice: null,
    variants: [],
    source: "tcgdex",
    updatedAt,
    ebayQuery: buildEbayQuery({
      name: card.name,
      setName: setCode.toUpperCase(),
      cardNumber: card.localId || null,
      language,
      category: "single"
    })
  };
}

export function filterCatalogItems(
  items: CatalogItem[],
  query: string,
  type: SearchFilterType,
  limit: number
): CatalogItem[] {
  const terms = query
    .toLowerCase()
    .trim()
    .split(/\s+/)
    .filter(Boolean);

  return items
    .filter((item) => {
      if (type === "english" && (item.language !== "en" || item.category !== "single")) {
        return false;
      }
      if (type === "japanese" && (item.language !== "ja" || item.category !== "single")) {
        return false;
      }
      if (type === "sealed" && item.category !== "sealed") {
        return false;
      }
      if (terms.length === 0) return true;
      const haystack = `${item.name} ${item.setName} ${item.setCode} ${item.cardNumber ?? ""}`.toLowerCase();
      return terms.every((t) => haystack.includes(t));
    })
    .slice(0, Math.max(1, Math.min(limit, 50)));
}

function isPocketCardId(cardId: string, image?: string | null): boolean {
  return isPocketCatalogItem({ id: `tcgdex-en-${cardId}`, imageUrl: image ?? null });
}

function rankBySetHint(items: CatalogItem[], hint: string | null): CatalogItem[] {
  if (!hint) return items;
  const h = hint.toLowerCase();
  const inSet = (item: CatalogItem) => {
    const parts = item.id.split("-");
    if (parts.length < 3) return false;
    return parts.slice(2).join("-").toLowerCase().startsWith(`${h}-`);
  };
  return [...items.filter(inSet), ...items.filter((i) => !inSet(i))];
}

/** Alternates English and Japanese results so one language can't crowd out the other. */
export function interleave<T extends { id: string }>(a: T[], b: T[]): T[] {
  const out: T[] = [];
  const seen = new Set<string>();
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    if (i < a.length && !seen.has(a[i].id)) {
      seen.add(a[i].id);
      out.push(a[i]);
    }
    if (i < b.length && !seen.has(b[i].id)) {
      seen.add(b[i].id);
      out.push(b[i]);
    }
  }
  return out;
}

export class FreeTcgProvider implements PricingProvider {
  public readonly name = "free-tcgdex-tcgcsv";
  private readonly fetchImpl: FetchLike;

  constructor(fetchImpl: FetchLike = (input, init) => fetch(input, init)) {
    this.fetchImpl = fetchImpl;
  }

  private async fetchJson<T>(url: string): Promise<T | null> {
    try {
      const res = await this.fetchImpl(url, {
        headers: {
          Accept: "application/json",
          "User-Agent": "CnGCollection-Worker/1.0"
        }
      });
      if (!res.ok) return null;
      return (await res.json()) as T;
    } catch {
      return null;
    }
  }

  private async loadGroupItems(
    categoryId: number,
    groupId: number,
    groupName: string,
    groupCode: string,
    env: WorkerEnv
  ): Promise<CatalogItem[]> {
    const cacheKey = `group-items:${categoryId}:${groupId}`;
    if (env.PRICE_CACHE) {
      const cached = await env.PRICE_CACHE.get<CatalogItem[]>(cacheKey, "json");
      if (cached && cached.length > 0) return cached;
    }

    const [productsRes, pricesRes] = await Promise.all([
      this.fetchJson<{ results?: TcgCsvProduct[] }>(
        `${TCGCSV_BASE}/${categoryId}/${groupId}/products`
      ),
      this.fetchJson<{ results?: TcgCsvPrice[] }>(
        `${TCGCSV_BASE}/${categoryId}/${groupId}/prices`
      )
    ]);

    const products = productsRes?.results ?? [];
    const prices = pricesRes?.results ?? [];
    if (products.length === 0) return [];

    const priceMap = new Map<number, TcgCsvPrice[]>();
    for (const p of prices) {
      const list = priceMap.get(p.productId) ?? [];
      list.push(p);
      priceMap.set(p.productId, list);
    }

    const updatedAt = new Date().toISOString();
    const items = products.map((product) =>
      normalizeTcgCsvItem(
        product,
        priceMap.get(product.productId) ?? [],
        categoryId,
        groupName,
        groupCode,
        updatedAt
      )
    );

    if (env.PRICE_CACHE && items.length > 0) {
      await env.PRICE_CACHE.put(cacheKey, JSON.stringify(items), {
        expirationTtl: 60 * 60 * 6 // 6 hours
      });
    }

    return items;
  }

  private async searchTcgDex(
    query: string,
    language: ItemLanguage,
    limit: number
  ): Promise<CatalogItem[]> {
    const trimmed = query.trim();
    if (!trimmed) return [];
    const url = `${TCGDEX_BASE}/${language}/cards?name=${encodeURIComponent(trimmed)}`;
    const cards = await this.fetchJson<TcgDexCardBrief[]>(url);
    if (!Array.isArray(cards)) return [];
    const updatedAt = new Date().toISOString();
    return cards
      .slice(0, limit)
      .map((c) => normalizeTcgDexBrief(c, language, updatedAt));
  }

  private async fetchDexBriefs(language: ItemLanguage, params: Record<string, string>): Promise<CatalogItem[]> {
    const qs = new URLSearchParams(params).toString();
    const cards = await this.fetchJson<TcgDexCardBrief[]>(`${TCGDEX_BASE}/${language}/cards?${qs}`);
    if (!Array.isArray(cards)) return [];
    const updatedAt = new Date().toISOString();
    return cards.map((c) => normalizeTcgDexBrief(c, language, updatedAt)).filter((c) => !isPocketCatalogItem(c));
  }

  private async fetchDexCardById(cardId: string, languages: ItemLanguage[]): Promise<CatalogItem[]> {
    for (const language of languages) {
      const detail = await this.fetchJson<TcgDexCardDetail>(
        `${TCGDEX_BASE}/${language}/cards/${encodeURIComponent(cardId)}`
      );
      if (!detail || !detail.id) continue;
      if (isPocketCardId(cardId, detail.image)) continue;
      const updatedAt = new Date().toISOString();
      const item = normalizeTcgDexBrief(detail, language, updatedAt);
      if (detail.set?.name) {
        item.setName = detail.set.name;
      }
      return [item];
    }
    return [];
  }

  private exactNumber(items: CatalogItem[], localId: string): CatalogItem[] {
    const wanted = normalizeLocalId(localId);
    return items.filter((i) => normalizeLocalId(i.cardNumber) === wanted);
  }

  /**
   * TCGdex lookup for one language that understands name + collector number, promo numbers,
   * card ids and bare numbers (parity with the iOS PricingAPIClient fallback).
   */
  private async searchDexParsed(
    parsed: ParsedSearchQuery,
    language: ItemLanguage,
    limit: number
  ): Promise<CatalogItem[]> {
    if (parsed.cardId) {
      const languages: ItemLanguage[] = language === "ja" ? ["ja", "en"] : ["en", "ja"];
      for (const id of [parsed.cardId, ...parsed.alternateCardIds]) {
        let found = await this.fetchDexCardById(id, languages);
        if (language === "ja") found = found.filter((i) => i.language === "ja");
        if (found.length > 0) {
          if (parsed.name) {
            const matching = found.filter((i) => nameMatches(i.name, parsed.name));
            if (matching.length > 0) return matching;
          }
          return found;
        }
      }
      if (parsed.localId && /^(svp|mep|swshp|smp|xyp|bwp|dpp|hgssp)-/i.test(parsed.cardId)) {
        return this.exactNumber(await this.fetchDexBriefs(language, { localId: parsed.localId }), parsed.localId).slice(0, limit);
      }
      return [];
    }

    if (!parsed.name && parsed.localId) {
      const byNumber = this.exactNumber(
        await this.fetchDexBriefs(language, { localId: parsed.localId }),
        parsed.localId
      );
      return rankBySetHint(byNumber, parsed.setHint).slice(0, limit);
    }

    const rawIsNumber = parsed.raw.length > 0 && /^\d+$/.test(parsed.raw);
    if (rawIsNumber) {
      return this.exactNumber(await this.fetchDexBriefs(language, { localId: parsed.raw }), parsed.raw).slice(0, limit);
    }

    const name = parsed.name || parsed.raw;
    if (parsed.localId) {
      // 1. name + localId
      const narrowed = this.exactNumber(
        await this.fetchDexBriefs(language, { name, localId: parsed.localId }),
        parsed.localId
      );
      if (narrowed.length > 0) return narrowed.slice(0, limit);
      // 2. localId only, filtered by hyphen/space-insensitive name ("Mewtwo GX" == "Mewtwo-GX")
      const byNumber = this.exactNumber(
        await this.fetchDexBriefs(language, { localId: parsed.localId }),
        parsed.localId
      ).filter((i) => nameMatches(i.name, name));
      if (byNumber.length > 0) return byNumber.slice(0, limit);
    }
    // 3. name only
    return (await this.fetchDexBriefs(language, { name })).slice(0, limit);
  }

  async search(params: SearchParams, env: WorkerEnv): Promise<CatalogItem[]> {
    const query = params.query.trim();
    const limit = Math.max(1, Math.min(params.limit || 30, 50));
    if (!query) return [];
    const parsed = parseSearchQuery(query);
    if (parsed.punctuationOnly) return [];

    // 1. Load featured tcgcsv groups (fast priced English singles, Japanese singles & sealed)
    const groupPromises: Promise<CatalogItem[]>[] = [];
    if (params.type !== "japanese") {
      for (const g of FEATURED_EN_GROUPS) {
        groupPromises.push(
          this.loadGroupItems(TCGCSV_CATEGORY_EN, g.groupId, g.name, g.code, env)
        );
      }
    }
    if (params.type !== "english") {
      for (const g of FEATURED_JA_GROUPS) {
        groupPromises.push(
          this.loadGroupItems(TCGCSV_CATEGORY_JA, g.groupId, g.name, g.code, env)
        );
      }
    }

    const tcgCsvBatches = await Promise.all(groupPromises);
    // Match featured products on the name portion ("Charizard ex 199/165" -> "Charizard ex"),
    // then narrow to the collector number when one was given.
    const featuredQuery = parsed.barcode ? query : parsed.name;
    let tcgCsvMatches =
      parsed.barcode || (!featuredQuery && parsed.localId)
        ? []
        : filterCatalogItems(tcgCsvBatches.flat(), featuredQuery, params.type, limit * 2);
    if (parsed.localId) {
      const wanted = normalizeLocalId(parsed.localId);
      tcgCsvMatches = tcgCsvMatches.filter((i) => normalizeLocalId(i.cardNumber) === wanted);
    }
    tcgCsvMatches = tcgCsvMatches.filter((i) => !isPocketCatalogItem(i)).slice(0, limit);

    // Sort priced items first, higher market value first for cleaner collector results
    tcgCsvMatches.sort((a, b) => (b.marketPrice ?? -1) - (a.marketPrice ?? -1));

    if (params.type === "sealed" || tcgCsvMatches.length >= limit) {
      return tcgCsvMatches.slice(0, limit);
    }

    // 2. Supplement with TCGdex for broad English & Japanese card catalog coverage
    const languages: ItemLanguage[] =
      params.type === "english" ? ["en"] : params.type === "japanese" ? ["ja"] : ["en", "ja"];
    const dexBatches = await Promise.all(languages.map((lang) => this.searchDexParsed(parsed, lang, limit)));
    const dexResults =
      dexBatches.length === 2 ? interleave(dexBatches[0], dexBatches[1]) : dexBatches.flat();
    const seen = new Set(tcgCsvMatches.map((i) => `${i.language}:${i.name.toLowerCase()}:${normalizeLocalId(i.cardNumber)}`));
    const seenIds = new Set(tcgCsvMatches.map((i) => i.id));

    const merged = [...tcgCsvMatches];
    for (const item of dexResults) {
      if (isPocketCatalogItem(item)) continue;
      const key = `${item.language}:${item.name.toLowerCase()}:${normalizeLocalId(item.cardNumber)}`;
      if (!seen.has(key) && !seenIds.has(item.id)) {
        seen.add(key);
        seenIds.add(item.id);
        merged.push(item);
      }
      if (merged.length >= limit) break;
    }

    return merged;
  }

  private async getPriceHistory(id: string, env: WorkerEnv): Promise<PriceHistoryPoint[]> {
    if (!env.PRICE_CACHE) return [];
    const history = await env.PRICE_CACHE.get<PriceHistoryPoint[]>(`history:${id}`, "json");
    return Array.isArray(history) ? history : [];
  }

  async getItem(id: string, env: WorkerEnv): Promise<CatalogItemDetail | null> {
    const history = await this.getPriceHistory(id, env);

    // Format: tcgcsv-<categoryId>-<groupId>-<productId>
    if (id.startsWith("tcgcsv-")) {
      const parts = id.split("-");
      if (parts.length === 4) {
        const categoryId = Number(parts[1]);
        const groupId = Number(parts[2]);
        const allGroups = [...FEATURED_EN_GROUPS, ...FEATURED_JA_GROUPS];
        const meta = allGroups.find((g) => g.groupId === groupId);
        const items = await this.loadGroupItems(
          categoryId,
          groupId,
          meta?.name ?? `Set ${groupId}`,
          meta?.code ?? String(groupId),
          env
        );
        const found = items.find((i) => i.id === id);
        if (found) {
          const withToday =
            found.marketPrice && history.length === 0
              ? [{ date: todayIsoDate(), marketPrice: found.marketPrice }]
              : history;
          return {
            ...found,
            rarity: null,
            priceHistory: withToday
          };
        }
      }
    }

    // Format: tcgdex-<en|ja>-<cardId>
    if (id.startsWith("tcgdex-")) {
      const [, langRaw, ...rest] = id.split("-");
      const language: ItemLanguage = langRaw === "ja" ? "ja" : "en";
      const cardId = rest.join("-");
      const detail = await this.fetchJson<TcgDexCardDetail>(
        `${TCGDEX_BASE}/${language}/cards/${encodeURIComponent(cardId)}`
      );
      if (!detail) return null;
      const setName = detail.set?.name || detail.set?.id || cardId.split("-")[0] || "Pokemon";
      const setCode = (detail.set?.id || cardId.split("-")[0] || "").toUpperCase();
      return {
        id,
        name: detail.name,
        setName,
        setCode,
        cardNumber: detail.localId || null,
        language,
        category: "single",
        imageUrl: detail.image ? `${detail.image}/high.webp` : null,
        marketPrice: null,
        variants: [],
        source: "tcgdex",
        updatedAt: new Date().toISOString(),
        ebayQuery: buildEbayQuery({
          name: detail.name,
          setName,
          cardNumber: detail.localId || null,
          language,
          category: "single"
        }),
        rarity: detail.rarity ?? null,
        priceHistory: history
      };
    }

    return null;
  }

  async getMovers(env: WorkerEnv): Promise<MoversResponse> {
    const asOfDate = todayIsoDate();
    const batches = await Promise.all([
      ...FEATURED_EN_GROUPS.slice(0, 3).map((g) =>
        this.loadGroupItems(TCGCSV_CATEGORY_EN, g.groupId, g.name, g.code, env)
      ),
      ...FEATURED_JA_GROUPS.slice(0, 1).map((g) =>
        this.loadGroupItems(TCGCSV_CATEGORY_JA, g.groupId, g.name, g.code, env)
      )
    ]);

    const pricedItems = batches
      .flat()
      .filter((item) => typeof item.marketPrice === "number" && item.marketPrice >= 15)
      .sort((a, b) => (b.marketPrice ?? 0) - (a.marketPrice ?? 0))
      .slice(0, 40);

    const enriched: MoverItem[] = await Promise.all(
      pricedItems.map(async (item) => {
        const history = await this.getPriceHistory(item.id, env);
        const change = computeDailyChange(history);
        return {
          ...item,
          previousPrice: change.previousPrice,
          changeAmount: change.changeAmount,
          changePercent: change.changePercent,
          hasDailyChange: change.hasDailyChange
        };
      })
    );

    const withChanges = enriched.filter((m) => m.hasDailyChange && m.changePercent !== null);
    if (withChanges.length > 0) {
      const gainers = withChanges
        .filter((m) => (m.changePercent ?? 0) > 0)
        .sort((a, b) => (b.changePercent ?? 0) - (a.changePercent ?? 0))
        .slice(0, 15);
      const losers = withChanges
        .filter((m) => (m.changePercent ?? 0) < 0)
        .sort((a, b) => (a.changePercent ?? 0) - (b.changePercent ?? 0))
        .slice(0, 15);
      return {
        hasDailyChange: true,
        asOfDate,
        gainers,
        losers,
        trending: enriched.slice(0, 15)
      };
    }

    // Honest day-1 state: no fabricated % changes
    return {
      hasDailyChange: false,
      asOfDate,
      gainers: [],
      losers: [],
      trending: enriched.slice(0, 20)
    };
  }

  async refreshDailySnapshots(env: WorkerEnv): Promise<{ updatedItems: number; date: string }> {
    const date = todayIsoDate();
    if (!env.PRICE_CACHE) {
      return { updatedItems: 0, date };
    }

    const groups = [
      ...FEATURED_EN_GROUPS.map((g) => ({ ...g, categoryId: TCGCSV_CATEGORY_EN })),
      ...FEATURED_JA_GROUPS.map((g) => ({ ...g, categoryId: TCGCSV_CATEGORY_JA }))
    ];

    let updatedItems = 0;
    for (const g of groups) {
      // Clear cached group list so cron pulls fresh daily tcgcsv prices
      await env.PRICE_CACHE.delete(`group-items:${g.categoryId}:${g.groupId}`);
      const items = await this.loadGroupItems(g.categoryId, g.groupId, g.name, g.code, env);
      // Record daily snapshots for top valued singles & sealed items in each group
      const top = items
        .filter((i) => typeof i.marketPrice === "number" && i.marketPrice >= 10)
        .sort((a, b) => (b.marketPrice ?? 0) - (a.marketPrice ?? 0))
        .slice(0, 50);

      for (const item of top) {
        if (item.marketPrice === null) continue;
        const key = `history:${item.id}`;
        const existing = (await env.PRICE_CACHE.get<PriceHistoryPoint[]>(key, "json")) ?? [];
        const next = appendDailySnapshot(existing, date, item.marketPrice);
        await env.PRICE_CACHE.put(key, JSON.stringify(next));
        updatedItems += 1;
      }
    }

    return { updatedItems, date };
  }
}
