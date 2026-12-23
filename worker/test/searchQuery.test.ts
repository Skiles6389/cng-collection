import { describe, expect, it, vi } from "vitest";
import {
  isPocketCatalogItem,
  isPunctuationOnly,
  nameMatches,
  parseSearchQuery
} from "../src/utils/searchQuery.js";
import { FreeTcgProvider } from "../src/providers/freeProvider.js";

describe("Worker search query parsing (parity with iOS)", () => {
  it("splits name + collector number", () => {
    const p = parseSearchQuery("Charizard ex 199/165");
    expect(p.name).toBe("Charizard ex");
    expect(p.localId).toBe("199");
    const m = parseSearchQuery("Mewtwo GX SV59/SV94");
    expect(m.name).toBe("Mewtwo GX");
    expect(m.localId).toBe("SV59");
  });

  it("recognizes promo numbers", () => {
    expect(parseSearchQuery("SWSH050").cardId).toBe("swshp-SWSH050");
    expect(parseSearchQuery("SWSH-050").cardId).toBe("swshp-SWSH050");
    expect(parseSearchQuery("SM210").localId).toBe("SM210");
    expect(parseSearchQuery("SVP 085").cardId).toBe("svp-085");
    expect(parseSearchQuery("SVP085").cardId).toBe("svp-085");
    const named = parseSearchQuery("Charizard SWSH050");
    expect(named.name).toBe("Charizard");
    expect(named.cardId).toBe("swshp-SWSH050");
  });

  it("keeps real card ids and hyphenated names", () => {
    expect(parseSearchQuery("bw8-134").cardId).toBe("bw8-134");
    expect(parseSearchQuery("Ho-Oh").cardId).toBeNull();
    expect(parseSearchQuery("Porygon-Z").name).toBe("Porygon-Z");
  });

  it("handles #, spaced slashes, Japanese promo fractions and trailing language words", () => {
    expect(parseSearchQuery("#134").localId).toBe("134");
    expect(parseSearchQuery("Charizard ex 199 / 165").localId).toBe("199");
    const jp = parseSearchQuery("173/SV-P");
    expect(jp.localId).toBe("173");
    expect(jp.setHint).toBe("SV-P");
    const lang = parseSearchQuery("Pikachu 173/165 Japanese");
    expect(lang.name).toBe("Pikachu");
    expect(lang.localId).toBe("173");
  });

  it("detects punctuation-only queries and matches names ignoring hyphens", () => {
    expect(isPunctuationOnly("...")).toBe(true);
    expect(parseSearchQuery("...").punctuationOnly).toBe(true);
    expect(nameMatches("Mewtwo-GX", "Mewtwo GX")).toBe(true);
    expect(nameMatches("Pikachu", "Charizard")).toBe(false);
  });

  it("identifies digital TCG Pocket cards", () => {
    expect(isPocketCatalogItem({ id: "tcgdex-en-A2b-010", imageUrl: "https://assets.tcgdex.net/en/tcgp/A2b/010/high.webp" })).toBe(true);
    expect(isPocketCatalogItem({ id: "tcgdex-en-B1a-001" })).toBe(true);
    expect(isPocketCatalogItem({ id: "tcgdex-en-sv03.5-199", imageUrl: "https://assets.tcgdex.net/en/sv/sv03.5/199/high.webp" })).toBe(false);
    expect(isPocketCatalogItem({ id: "tcgdex-en-tk-hs-r-2" })).toBe(false);
    expect(isPocketCatalogItem({ id: "tcgcsv-85-1-2" })).toBe(false);
  });
});

type Route = (url: string) => unknown;

function providerWith(route: Route, calls: string[]) {
  const fetchImpl = vi.fn(async (input: RequestInfo | URL) => {
    const url = String(input);
    calls.push(url);
    const body = route(url);
    if (body === undefined) return new Response("not found", { status: 404 });
    return new Response(JSON.stringify(body), { status: 200, headers: { "Content-Type": "application/json" } });
  });
  return new FreeTcgProvider(fetchImpl as never);
}

const groupsEmpty = { results: [] };

describe("Worker search behaviour", () => {
  it("finds Mewtwo-GX SV59 when the combined name+number query is empty", async () => {
    const calls: string[] = [];
    const provider = providerWith((url) => {
      if (url.includes("/groups")) return groupsEmpty;
      if (url.includes("tcgcsv")) return { results: [] };
      const u = new URL(url);
      if (u.pathname.endsWith("/cards")) {
        const name = u.searchParams.get("name");
        const localId = u.searchParams.get("localId");
        if (name && localId) return [];
        if (localId === "SV59") return [{ id: "sma-SV59", localId: "SV59", name: "Mewtwo-GX" }];
        if (name === "Mewtwo GX") return [{ id: "sm3.5-39", localId: "39", name: "Mewtwo GX" }];
        return [];
      }
      return undefined;
    }, calls);
    const items = await provider.search({ query: "Mewtwo GX SV59/SV94", type: "english", limit: 30 }, {});
    expect(items.map((i) => i.id)).toEqual(["tcgdex-en-sma-SV59"]);
  });

  it("resolves promo numbers via promo card ids", async () => {
    const calls: string[] = [];
    const provider = providerWith((url) => {
      if (url.includes("/groups")) return groupsEmpty;
      if (url.endsWith("/en/cards/swshp-SWSH050")) return { id: "swshp-SWSH050", localId: "SWSH050", name: "Charizard V", set: { id: "swshp", name: "SWSH Black Star Promos" } };
      if (url.endsWith("/en/cards/svp-085")) return { id: "svp-085", localId: "085", name: "Pikachu with Grey Felt Hat" };
      if (url.includes("/cards")) return [];
      return undefined;
    }, calls);
    const a = await provider.search({ query: "SWSH050", type: "english", limit: 30 }, {});
    expect(a.map((i) => i.id)).toEqual(["tcgdex-en-swshp-SWSH050"]);
    const b = await provider.search({ query: "SVP 085", type: "english", limit: 30 }, {});
    expect(b.map((i) => i.id)).toEqual(["tcgdex-en-svp-085"]);
  });

  it("filters digital Pocket cards and skips punctuation-only queries", async () => {
    const calls: string[] = [];
    const provider = providerWith((url) => {
      if (url.includes("/groups")) return groupsEmpty;
      if (url.includes("/cards")) {
        return [
          { id: "sv03.5-006", localId: "006", name: "Charizard ex", image: "https://assets.tcgdex.net/en/sv/sv03.5/006" },
          { id: "A2b-010", localId: "010", name: "Charizard ex", image: "https://assets.tcgdex.net/en/tcgp/A2b/010" }
        ];
      }
      return undefined;
    }, calls);
    const items = await provider.search({ query: "Charizard ex", type: "english", limit: 30 }, {});
    expect(items.map((i) => i.id)).toEqual(["tcgdex-en-sv03.5-006"]);

    const before = calls.length;
    const none = await provider.search({ query: "...", type: "all", limit: 30 }, {});
    expect(none).toEqual([]);
    expect(calls.length).toBe(before);
  });
});
