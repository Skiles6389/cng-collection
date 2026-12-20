import { describe, expect, it } from "vitest";
import { createWorkerHandler } from "../src/index.js";
import {
  filterCatalogItems,
  normalizeTcgCsvItem,
  normalizeTcgDexBrief
} from "../src/providers/freeProvider.js";
import type { CatalogItem, PricingProvider } from "../src/providers/types.js";
import { classifyCategory, extractCardNumber } from "../src/utils/classify.js";
import { buildEbayQuery } from "../src/utils/ebay.js";
import { appendDailySnapshot, computeDailyChange } from "../src/utils/history.js";

describe("classifyCategory & language/card number normalization", () => {
  it("classifies English and Japanese singles vs sealed products", () => {
    expect(classifyCategory("Charizard ex - 199/165")).toBe("single");
    expect(classifyCategory("151 Booster Box")).toBe("sealed");
    expect(classifyCategory("Prismatic Evolutions Elite Trainer Box")).toBe("sealed");
    expect(classifyCategory("Scarlet & Violet 151 Mini Tin")).toBe("sealed");
    expect(classifyCategory("Surging Sparks Sleeved Booster Pack")).toBe("sealed");
    expect(
      classifyCategory("Booster Box Promo Card", [{ name: "Number", value: "SVP 044" }])
    ).toBe("single");
  });

  it("extracts card numbers from extendedData or name", () => {
    expect(extractCardNumber("Umbreon VMAX 215/203")).toBe("215/203");
    expect(
      extractCardNumber("Pikachu", [{ name: "Number", value: "173/165" }])
    ).toBe("173/165");
    expect(extractCardNumber("151 Booster Box")).toBeNull();
  });

  it("normalizes tcgcsv items for English single, Japanese single, and Sealed", () => {
    const enSingle = normalizeTcgCsvItem(
      {
        productId: 101,
        name: "Charizard ex - 199/165",
        cleanName: "Charizard ex",
        imageUrl: "https://example.com/zard.jpg",
        groupId: 23237,
        extendedData: [{ name: "Number", value: "199/165" }]
      },
      [{ productId: 101, subTypeName: "Holofoil", marketPrice: 214.55, lowPrice: 195.0, midPrice: 218.0, highPrice: 260.0 }],
      3,
      "Scarlet & Violet: 151",
      "MEW",
      "2026-12-20T12:00:00Z"
    );
    expect(enSingle.language).toBe("en");
    expect(enSingle.category).toBe("single");
    expect(enSingle.cardNumber).toBe("199/165");
    expect(enSingle.marketPrice).toBe(214.55);
    expect(enSingle.ebayQuery).toContain("Charizard ex");
    expect(enSingle.ebayQuery).toContain("199/165");

    const jaSingle = normalizeTcgCsvItem(
      {
        productId: 202,
        name: "Pikachu Master Ball Reverse 025/165",
        groupId: 23175,
        extendedData: [{ name: "Number", value: "025/165" }]
      },
      [{ productId: 202, subTypeName: "Reverse Holofoil", marketPrice: 310.0 }],
      85,
      "Pokemon Card 151 (JP)",
      "SV2a",
      "2026-12-20T12:00:00Z"
    );
    expect(jaSingle.language).toBe("ja");
    expect(jaSingle.category).toBe("single");
    expect(jaSingle.ebayQuery).toContain("Japanese");

    const sealed = normalizeTcgCsvItem(
      {
        productId: 303,
        name: "Scarlet & Violet 151 Booster Bundle",
        groupId: 23237
      },
      [{ productId: 303, subTypeName: "Normal", marketPrice: 64.99 }],
      3,
      "Scarlet & Violet: 151",
      "MEW",
      "2026-12-20T12:00:00Z"
    );
    expect(sealed.category).toBe("sealed");
    expect(sealed.cardNumber).toBeNull();
    expect(sealed.ebayQuery).toContain("Sealed");
  });

  it("normalizes TCGdex brief items with high.webp image URL", () => {
    const item = normalizeTcgDexBrief(
      { id: "sv03.5-199", localId: "199", name: "Charizard ex", image: "https://assets.tcgdex.net/en/sv/sv03.5/199" },
      "en",
      "2026-12-20T12:00:00Z"
    );
    expect(item.id).toBe("tcgdex-en-sv03.5-199");
    expect(item.imageUrl).toBe("https://assets.tcgdex.net/en/sv/sv03.5/199/high.webp");
  });
});

describe("buildEbayQuery", () => {
  it("builds accurate eBay sold-comp queries with Japanese and grade tokens", () => {
    const q = buildEbayQuery({
      name: "Umbreon VMAX",
      setName: "Evolving Skies",
      cardNumber: "215/203",
      language: "en",
      category: "single",
      grade: "PSA 10"
    });
    expect(q).toBe("Pokemon Umbreon VMAX 215/203 Evolving Skies PSA 10");

    const jp = buildEbayQuery({
      name: "Pikachu",
      setName: "SV2a",
      cardNumber: "173/165",
      language: "ja",
      category: "single",
      grade: "Raw"
    });
    expect(jp).toContain("Japanese");
    expect(jp).not.toContain("Raw");
  });
});

describe("price history snapshot deduplication & daily change", () => {
  it("deduplicates same-day snapshots and sorts chronologically", () => {
    const initial = [
      { date: "2026-12-19", marketPrice: 100 },
      { date: "2026-12-18", marketPrice: 95 }
    ];
    const updated = appendDailySnapshot(initial, "2026-12-19", 104.25);
    expect(updated).toEqual([
      { date: "2026-12-18", marketPrice: 95 },
      { date: "2026-12-19", marketPrice: 104.25 }
    ]);
  });

  it("reports honest hasDailyChange=false when fewer than 2 snapshots exist", () => {
    expect(computeDailyChange([])).toEqual({
      hasDailyChange: false,
      previousPrice: null,
      changeAmount: null,
      changePercent: null
    });
    expect(computeDailyChange([{ date: "2026-12-20", marketPrice: 50 }]).hasDailyChange).toBe(false);
  });

  it("computes accurate daily change when >= 2 snapshots exist", () => {
    const res = computeDailyChange([
      { date: "2026-12-19", marketPrice: 100 },
      { date: "2026-12-20", marketPrice: 112.5 }
    ]);
    expect(res).toEqual({
      hasDailyChange: true,
      previousPrice: 100,
      changeAmount: 12.5,
      changePercent: 12.5
    });
  });
});

describe("search filtering and Worker HTTP router", () => {
  const sampleItems: CatalogItem[] = [
    {
      id: "tcgcsv-3-23237-101",
      name: "Charizard ex",
      setName: "Scarlet & Violet: 151",
      setCode: "MEW",
      cardNumber: "199/165",
      language: "en",
      category: "single",
      imageUrl: null,
      marketPrice: 215,
      variants: [],
      source: "tcgcsv",
      updatedAt: "2026-12-20T00:00:00Z",
      ebayQuery: "Pokemon Charizard ex 199/165"
    },
    {
      id: "tcgcsv-85-23175-202",
      name: "Charizard ex",
      setName: "Pokemon Card 151 (JP)",
      setCode: "SV2a",
      cardNumber: "201/165",
      language: "ja",
      category: "single",
      imageUrl: null,
      marketPrice: 165,
      variants: [],
      source: "tcgcsv",
      updatedAt: "2026-12-20T00:00:00Z",
      ebayQuery: "Pokemon Charizard ex 201/165 Japanese"
    },
    {
      id: "tcgcsv-3-23237-303",
      name: "151 Booster Box",
      setName: "Scarlet & Violet: 151",
      setCode: "MEW",
      cardNumber: null,
      language: "en",
      category: "sealed",
      imageUrl: null,
      marketPrice: 110,
      variants: [],
      source: "tcgcsv",
      updatedAt: "2026-12-20T00:00:00Z",
      ebayQuery: "Pokemon 151 Booster Box Sealed"
    }
  ];

  it("filters by type: english, japanese, sealed, all", () => {
    expect(filterCatalogItems(sampleItems, "charizard", "english", 10)).toHaveLength(1);
    expect(filterCatalogItems(sampleItems, "charizard", "japanese", 10)).toHaveLength(1);
    expect(filterCatalogItems(sampleItems, "151", "sealed", 10)).toHaveLength(1);
    expect(filterCatalogItems(sampleItems, "151", "all", 10)).toHaveLength(3);
  });

  it("serves /api/health, /api/search, /api/item/:id, and /api/movers", async () => {
    const mockProvider: PricingProvider = {
      name: "mock",
      async search({ query, type, limit }) {
        return filterCatalogItems(sampleItems, query, type, limit);
      },
      async getItem(id) {
        const found = sampleItems.find((i) => i.id === id);
        return found ? { ...found, priceHistory: [{ date: "2026-12-20", marketPrice: 215 }] } : null;
      },
      async getMovers() {
        return {
          hasDailyChange: false,
          asOfDate: "2026-12-20",
          gainers: [],
          losers: [],
          trending: sampleItems.map((i) => ({
            ...i,
            previousPrice: null,
            changeAmount: null,
            changePercent: null,
            hasDailyChange: false
          }))
        };
      },
      async refreshDailySnapshots() {
        return { updatedItems: 3, date: "2026-12-20" };
      }
    };

    const handler = createWorkerHandler(mockProvider);

    const healthRes = await handler.fetch(new Request("https://api.example.com/api/health"), {});
    expect(healthRes.status).toBe(200);
    expect((await healthRes.json() as { ok: boolean }).ok).toBe(true);

    const searchRes = await handler.fetch(
      new Request("https://api.example.com/api/search?q=charizard&type=japanese"),
      {}
    );
    expect(searchRes.status).toBe(200);
    const searchJson = (await searchRes.json()) as { count: number; items: CatalogItem[] };
    expect(searchJson.count).toBe(1);
    expect(searchJson.items[0].language).toBe("ja");

    const itemRes = await handler.fetch(
      new Request("https://api.example.com/api/item/tcgcsv-3-23237-101"),
      {}
    );
    expect(itemRes.status).toBe(200);

    const moversRes = await handler.fetch(new Request("https://api.example.com/api/movers"), {});
    expect(moversRes.status).toBe(200);
    const moversJson = (await moversRes.json()) as { hasDailyChange: boolean; trending: unknown[] };
    expect(moversJson.hasDailyChange).toBe(false);
    expect(moversJson.trending.length).toBe(3);
  });
});
