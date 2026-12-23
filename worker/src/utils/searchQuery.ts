/**
 * Query parsing and digital-card filtering, kept in parity with
 * ios/CnGCollection/Services/SearchQueryParser.swift.
 */

export interface ParsedSearchQuery {
  raw: string;
  name: string;
  localId: string | null;
  cardId: string | null;
  alternateCardIds: string[];
  barcode: string | null;
  setHint: string | null;
  punctuationOnly: boolean;
}

const FRACTION = /^[A-Za-z]{0,4}\d{1,4}[a-z]?\/[A-Za-z0-9]{1,5}(?:-[A-Za-z0-9]{1,3})?$/i;
const CARD_ID = /^[A-Za-z0-9.]{1,12}-[A-Za-z]{0,4}\d{1,4}[a-z]?$/i;
const PREFIXED_PROMO = /^(SWSH|HGSS|SM|XY|BW|DP)-?(\d{1,3}[A-Za-z]?)$/i;
const CODED_PROMO = /^(SVP|MEP)\s?-?\s?(\d{1,3})$/i;
const TRAILING_LANGUAGE = new Set(["japanese", "japan", "jp", "jpn", "english", "eng", "en"]);

const PROMO_SET_IDS: Record<string, string> = {
  SWSH: "swshp",
  SM: "smp",
  XY: "xyp",
  BW: "bwp",
  DP: "dpp",
  HGSS: "hgssp"
};

export function isBarcode(s: string): boolean {
  const digits = s.replace(/\D/g, "");
  return /^[\d\s-]+$/.test(s) && digits.length >= 8 && digits.length <= 14;
}

export function isPunctuationOnly(s: string): boolean {
  const t = s.trim();
  return t.length > 0 && !/[\p{L}\p{N}]/u.test(t);
}

export function localIdFrom(token: string): string {
  let t = token.trim();
  if (t.startsWith("#")) t = t.slice(1);
  const slash = t.indexOf("/");
  if (slash >= 0) t = t.slice(0, slash);
  return t.trim();
}

export function normalizeLocalId(raw: string | null | undefined): string {
  let s = localIdFrom(raw ?? "").toLowerCase();
  while (s.length > 1 && s.startsWith("0")) s = s.slice(1);
  return s;
}

export function normalizedNameKey(s: string): string {
  return s
    .normalize("NFKD")
    .replace(/\p{M}/gu, "")
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]/gu, "");
}

export function nameMatches(cardName: string, query: string): boolean {
  const q = normalizedNameKey(query);
  if (!q) return true;
  return normalizedNameKey(cardName).includes(q);
}

export function promoNumber(text: string): { localId: string; cardIds: string[] } | null {
  const t = text.trim();
  const prefixed = PREFIXED_PROMO.exec(t);
  if (prefixed) {
    const prefix = prefixed[1].toUpperCase();
    const local = prefix + prefixed[2].toUpperCase();
    return { localId: local, cardIds: [`${PROMO_SET_IDS[prefix]}-${local}`] };
  }
  const coded = CODED_PROMO.exec(t);
  if (coded) {
    const setId = coded[1].toLowerCase();
    const digits = coded[2];
    const padded = digits.padStart(3, "0");
    const unpadded = digits.replace(/^0+(?=.)/, "");
    const ids = [`${setId}-${padded}`];
    if (unpadded !== padded) ids.push(`${setId}-${unpadded}`);
    return { localId: padded, cardIds: ids };
  }
  return null;
}

function setHintFromFraction(token: string): string | null {
  const slash = token.indexOf("/");
  if (slash < 0) return null;
  const denom = token.slice(slash + 1).trim();
  return /\p{L}/u.test(denom) ? denom.toUpperCase() : null;
}

function promoResult(raw: string, name: string, promo: { localId: string; cardIds: string[] }): ParsedSearchQuery {
  return {
    raw,
    name,
    localId: promo.localId,
    cardId: promo.cardIds[0],
    alternateCardIds: promo.cardIds.slice(1),
    barcode: null,
    setHint: null,
    punctuationOnly: false
  };
}

function base(raw: string, partial: Partial<ParsedSearchQuery>): ParsedSearchQuery {
  return {
    raw,
    name: raw,
    localId: null,
    cardId: null,
    alternateCardIds: [],
    barcode: null,
    setHint: null,
    punctuationOnly: false,
    ...partial
  };
}

const allDigits = (s: string) => s.length > 0 && /^\d+$/.test(s);
const allLetters = (s: string) => s.length > 0 && /^\p{L}+$/u.test(s);

export function parseSearchQuery(query: string): ParsedSearchQuery {
  const raw = query.trim();
  if (isPunctuationOnly(raw)) return base(raw, { name: "", punctuationOnly: true });
  if (isBarcode(raw)) return base(raw, { name: "", barcode: raw.replace(/\D/g, "") });

  const normalized = raw.replace(/\s*\/\s*/g, "/");
  let tokens = normalized.split(/\s+/).filter(Boolean);
  while (tokens.length >= 2 && TRAILING_LANGUAGE.has(tokens[tokens.length - 1].toLowerCase())) {
    tokens = tokens.slice(0, -1);
  }
  const joined = tokens.join(" ");

  if (tokens.length === 1) {
    const t = tokens[0].startsWith("#") ? tokens[0].slice(1) : tokens[0];
    const promo = promoNumber(t);
    if (promo) return promoResult(raw, "", promo);
    if (t !== tokens[0] && allDigits(t)) return base(raw, { name: "", localId: t });
  }
  if (
    tokens.length === 2 &&
    allLetters(tokens[0]) &&
    allDigits(tokens[1])
  ) {
    const promo = promoNumber(tokens.join(" "));
    if (promo) return promoResult(raw, "", promo);
  }
  if (tokens.length === 1 && CARD_ID.test(tokens[0])) {
    const idx = tokens[0].indexOf("-");
    return base(raw, { name: "", localId: tokens[0].slice(idx + 1), cardId: tokens[0] });
  }
  if (tokens.length === 1 && tokens[0].includes("/")) {
    const t = tokens[0].startsWith("#") ? tokens[0].slice(1) : tokens[0];
    if (FRACTION.test(t)) {
      return base(raw, { name: "", localId: localIdFrom(t), setHint: setHintFromFraction(t) });
    }
  }
  if (tokens.length >= 2) {
    const last = tokens[tokens.length - 1];
    const cleaned = last.startsWith("#") ? last.slice(1) : last;
    const isFraction = cleaned.includes("/") && FRACTION.test(cleaned);
    const isBare = allDigits(cleaned);
    if (isFraction || isBare) {
      const nameTokens = tokens.slice(0, -1);
      if (isBare && nameTokens.length >= 2) {
        const prev = nameTokens[nameTokens.length - 1];
        const promo = promoNumber(`${prev} ${cleaned}`);
        if (promo && allLetters(prev)) {
          return promoResult(raw, nameTokens.slice(0, -1).join(" "), promo);
        }
      }
      return base(raw, {
        name: nameTokens.join(" "),
        localId: localIdFrom(cleaned),
        setHint: isFraction ? setHintFromFraction(cleaned) : null
      });
    }
    const promo = promoNumber(cleaned);
    if (promo && /\d/.test(cleaned)) {
      return promoResult(raw, tokens.slice(0, -1).join(" "), promo);
    }
  }
  return base(raw, { name: joined });
}

const POCKET_SET = /^(P-A|[AB]\d{1,2}[a-z]?)$/i;

export function isPocketSetId(setId: string): boolean {
  return POCKET_SET.test(setId);
}

/** cardId is a TCGdex card id like "A2b-010"; image is the TCGdex image URL. */
export function isPocketCard(cardId: string, image?: string | null): boolean {
  if (image && image.toLowerCase().includes("/tcgp/")) return true;
  const parts = cardId.split("-");
  if (parts.length < 2) return false;
  for (let end = 1; end < parts.length; end++) {
    if (isPocketSetId(parts.slice(0, end).join("-"))) return true;
  }
  return false;
}

/** Catalog ids are "tcgdex-<lang>-<cardId>" or "tcgcsv-...". */
export function isPocketCatalogItem(item: { id: string; imageUrl?: string | null }): boolean {
  if (!item.id.startsWith("tcgdex-")) return false;
  if (item.imageUrl && item.imageUrl.toLowerCase().includes("/tcgp/")) return true;
  const parts = item.id.split("-");
  if (parts.length < 3) return false;
  return isPocketCard(parts.slice(2).join("-"));
}
