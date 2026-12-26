import { apiFetch } from './apiClient';

/**
 * The medium, style and materials lists a piece is posted with (`GET /api/catalog/piece-terms`).
 * They live on the server so a term can change without a new release; terms are shown exactly
 * as the server writes them. Material groups are for Studio 3's records only and never shown.
 *
 * Kept in memory and in localStorage, so the pickers open at once after the first visit; the
 * stored copy is refreshed in the background.
 */
const CACHE_KEY = 'piece_terms_v1';

let terms = null;
let pending = null;

function normalise(data) {
  const names = (raw) => (Array.isArray(raw) ? raw.map((t) => t?.name).filter((n) => typeof n === 'string') : []);
  const materials = (Array.isArray(data?.materials) ? data.materials : [])
    .filter((m) => typeof m?.name === 'string')
    .map((m) => ({ name: m.name, group: m.group ?? null }))
    .sort((a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase()));
  return {
    mediums: names(data?.mediums),
    styles: names(data?.styles),
    materials,
    maxStyles: data?.limits?.styles ?? 3,
    termLength: data?.limits?.termLength ?? 60,
  };
}

function readCache() {
  try {
    const raw = localStorage.getItem(CACHE_KEY);
    if (!raw) return null;
    const cached = JSON.parse(raw);
    return cached?.mediums?.length ? cached : null;
  } catch {
    return null;
  }
}

function fetchTerms() {
  pending ??= apiFetch('/api/catalog/piece-terms')
    .then((data) => {
      const fresh = normalise(data);
      if (!fresh.mediums.length) throw new Error("Couldn't load the list.");
      terms = fresh;
      try {
        localStorage.setItem(CACHE_KEY, JSON.stringify(fresh));
      } catch {
        /* storage full or blocked */
      }
      return fresh;
    })
    .finally(() => {
      pending = null;
    });
  return pending;
}

/** What's loaded now, if anything. */
export function currentPieceTerms() {
  return terms;
}

/** The lists: in memory, else this browser's copy (refreshed behind it), else the server. */
export async function loadPieceTerms() {
  if (terms) return terms;
  const cached = readCache();
  if (cached) {
    terms = cached;
    fetchTerms().catch(() => {});
    return cached;
  }
  return fetchTerms();
}

/** "Can't find it? Let us know.": sends the missing term to the Studio 3 team. It doesn't add it. */
export function requestTerm(list, term) {
  return apiFetch('/api/catalog/term-requests', {
    method: 'POST',
    body: { list, term: term.trim() },
    auth: true,
  });
}
