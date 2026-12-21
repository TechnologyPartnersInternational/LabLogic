export function recordedConditions(value: unknown): string {
  if (value == null || value === "") return "Not recorded";
  if (typeof value === "string") {
    if (!value.trim()) return "Not recorded";
    return value;
  }
  if (typeof value !== "object" || Array.isArray(value)) throw new Error("Invalid recorded sample conditions");
  const entries = Object.entries(value as Record<string, unknown>);
  if (!entries.length) return "Not recorded";
  return entries.sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0).map(([container, condition]) => {
    if (!container.trim() || typeof condition !== "string" || !condition.trim()) throw new Error("Invalid recorded container condition");
    return container + ": " + condition;
  }).join("; ");
}
