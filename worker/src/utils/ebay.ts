import type { ItemCategory, ItemLanguage } from "../providers/types.js";

export interface EbayQueryInput {
  name: string;
  setName?: string | null;
  cardNumber?: string | null;
  language: ItemLanguage;
  category: ItemCategory;
  grade?: string | null;
}

export function buildEbayQuery(input: EbayQueryInput): string {
  const parts: string[] = ["Pokemon"];
  const cleanName = input.name.trim();
  if (cleanName) parts.push(cleanName);

  if (input.cardNumber && !cleanName.includes(input.cardNumber)) {
    parts.push(input.cardNumber.trim());
  }

  if (
    input.setName &&
    !cleanName.toLowerCase().includes(input.setName.trim().toLowerCase())
  ) {
    parts.push(input.setName.trim());
  }

  if (input.language === "ja" && !/japanese/i.test(parts.join(" "))) {
    parts.push("Japanese");
  }

  if (input.category === "sealed" && !/sealed/i.test(parts.join(" "))) {
    parts.push("Sealed");
  }

  if (input.grade && input.grade.toLowerCase() !== "raw") {
    parts.push(input.grade.trim());
  }

  return parts.join(" ").replace(/\s+/g, " ").trim();
}
