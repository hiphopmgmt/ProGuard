export type MaryLocale = "pt-BR" | "en" | "es";
export type ClarificationReason =
  | "general"
  | "handoff"
  | "audio"
  | "media"
  | "conflict"
  | "payment"
  | "document"
  | "location"
  | "contact"
  | "confirmation"
  | "unsupported";
export function customerLocale(
  message: string,
  fallback?: MaryLocale,
): MaryLocale;
export function clarification(
  locale: MaryLocale,
  reason?: ClarificationReason,
): string;
