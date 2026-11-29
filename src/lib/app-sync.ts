/** Pemeriksaan versi aplikasi terpasang terhadap server. Murni; mudah diuji. */
export type ServerVersion = { version: string; build: string };

export function isOutdated(local: { version: string; build: string }, server: ServerVersion | null): boolean {
  if (!server) return false;
  // Build "dev" (lokal) tidak pernah dianggap usang.
  if (local.build === "dev" || server.build === "dev") return local.version !== server.version;
  return local.build !== server.build || local.version !== server.version;
}

export function parseServerVersion(x: unknown): ServerVersion | null {
  if (!x || typeof x !== "object") return null;
  const o = x as Record<string, unknown>;
  return typeof o.version === "string" && typeof o.build === "string" ? { version: o.version, build: o.build } : null;
}

export async function fetchServerVersion(): Promise<ServerVersion | null> {
  try {
    const r = await fetch("/api/version", { cache: "no-store" });
    if (!r.ok) return null;
    return parseServerVersion(await r.json());
  } catch { return null; }
}
