import { signal } from "@preact/signals";
import { connectionOf, type Session } from "../api/auth";
import { request } from "../api/client";
import { averages, mergeAverages, readAverages, setLibraryIds } from "./average";

// Same per-user DisplayPreferences record as the Apple clients. Only IDs, scores
// and timestamps cross devices. Never send the local export or feed username.
const path = "/DisplayPreferences/9dd2fcf167ac42ee953cc49f76d53730";
export const imported = signal(new Map<string, number>());

export function readPersonal(raw: string | undefined): Map<string, number> {
  const result = new Map<string, number>();
  if (!raw || raw.length > 500000) return result;
  try {
    for (const [id, score] of Object.entries(JSON.parse(raw))) {
      if (/^[1-9]\d{0,8}$/.test(id) && typeof score === "number" && score >= 0.5 && score <= 5 && Number.isInteger(score * 2))
        result.set(id, score);
    }
  } catch { /* Ignore malformed preferences. */ }
  return result;
}

export function shareRatings(session: Session, ids: string[]) {
  let stopped = false;
  let syncing = false;
  const connection = connectionOf(session);
  const query = { userId: session.userId, client: "wavetiletv" };
  async function sync() {
    if (syncing || !session.serverId) return;
    syncing = true;
    try {
      const record = await request<{ CustomPrefs?: Record<string, string> }>(connection, path, { query });
      if (stopped) return;
      const prefs = record.CustomPrefs ?? {};
      imported.value = readPersonal(prefs.lbMine);
      const remote = readAverages(prefs.lbScores ?? null);
      mergeAverages(remote);
      let changed = false;
      for (const id of ids) {
        const entry = averages.value.get(id);
        if (entry?.rating && entry.at > (remote.get(id)?.at ?? 0)) {
          remote.set(id, entry);
          changed = true;
        }
      }
      if (changed && remote.size <= 20000) {
        const lbScores = JSON.stringify([...remote].map(([id, v]) => [id, v.rating, v.count, v.at]));
        await request(connection, path, { method: "POST", query,
          body: { ...record, Client: query.client, CustomPrefs: { ...prefs, lbScores } } });
      }
    } catch { /* Offline or unsupported preferences: local scores still work. */ }
    finally { syncing = false; }
  }
  void sync().finally(() => { if (!stopped) setLibraryIds(ids); });
  const timer = setInterval(() => void sync(), 120000);
  return () => {
    stopped = true;
    clearInterval(timer);
    setLibraryIds([]);
    imported.value = new Map();
  };
}
