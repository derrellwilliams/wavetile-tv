// Local only. Pairs export films (no IDs) with library movies by title and year.
import type { Item } from "../api/items";
import type { Seen } from "./log";

/// Lower case, accents and punctuation gone, "&" as "and", leading article dropped, spaces folded.
export function normalize(title: string): string {
  return title
    .normalize("NFKD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/&/g, " and ")
    .replace(/[’']/g, "")
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim()
    .replace(/^(the|a|an) /, "");
}

export interface Matches {
  /// Library item id to the film logged for it.
  byItem: Map<string, Seen>;
  /// Logged films with no library movie.
  missing: Seen[];
}

/// Match by identity, so multiple library copies get the same result. Never guess
/// between remakes or unrelated films with the same normalized name and year.
export function matchLibrary(log: Seen[], library: readonly Item[]): Matches {
  const titles = new Map<string, Seen[]>();
  for (const film of log) {
    const key = normalize(film.name);
    if (key) titles.set(key, [...(titles.get(key) ?? []), film]);
  }
  const byItem = new Map<string, Seen>();
  const matches = new Map<string, Set<Seen>>();
  const movies = library.filter(item => item.type === "Movie");
  // Exact years claim films first; a ±1-year match only takes a film nobody else claims.
  const claims: { id: string; film: Seen; exact: boolean }[] = [];
  for (const movie of movies) {
    if (!movie.year) continue;
    const names = new Set([normalize(movie.name), normalize(movie.originalTitle ?? "")]);
    const candidates = [...names].flatMap(name => titles.get(name) ?? []);
    const exact = candidates.filter(f => f.year === movie.year);
    const id = movie.tmdb ?? movie.id;
    if (exact.length === 1) claims.push({ id, film: exact[0]!, exact: true });
    else if (candidates.length === 1 && Math.abs(candidates[0]!.year - movie.year) === 1) {
      claims.push({ id, film: candidates[0]!, exact: false });
    }
  }
  const exactFilms = new Set(claims.filter(c => c.exact).map(c => c.film));
  const fallbackIds = new Map<Seen, Set<string>>();
  for (const c of claims) {
    if (!c.exact) fallbackIds.set(c.film, (fallbackIds.get(c.film) ?? new Set()).add(c.id));
  }
  for (const { id, film, exact } of claims) {
    if (!exact && (exactFilms.has(film) || fallbackIds.get(film)!.size > 1)) continue;
    matches.set(id, (matches.get(id) ?? new Set()).add(film));
  }
  const used = new Set<Seen>();
  for (const movie of movies) {
    const found = matches.get(movie.tmdb ?? movie.id);
    if (found?.size !== 1) continue;
    const film = [...found][0]!;
    byItem.set(movie.id, film);
    used.add(film);
  }
  return { byItem, missing: log.filter(film => !used.has(film)) };
}
