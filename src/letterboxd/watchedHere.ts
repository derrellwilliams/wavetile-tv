/// Movies marked watched in this app. Once a Letterboxd log is loaded it decides what counts as
/// watched for movies, and Jellyfin's played flag is ignored; a movie marked watched here (long
/// press, "Mark as watched") counts too, so it leaves "New to You" and the spotlight at once,
/// without waiting for a Letterboxd entry. Kept across restarts.
import { signal } from "@preact/signals";
import { load, save } from "../api/storage";

const KEY = "watchedHere";
/// Item ids, as `toItem` checks them.
const ID = /^[0-9a-f-]{32,36}$/i;
const MAX = 2000;

function read(): ReadonlySet<string> {
  try {
    const parsed: unknown = JSON.parse(load(KEY) ?? "[]");
    if (!Array.isArray(parsed)) return new Set();
    return new Set(parsed.filter((id): id is string => typeof id === "string" && ID.test(id)).slice(-MAX));
  } catch {
    return new Set();
  }
}

export const watchedHere = signal<ReadonlySet<string>>(read());

export function setWatchedHere(id: string, on: boolean): void {
  if (!ID.test(id) || watchedHere.value.has(id) === on) return;
  const next = new Set(watchedHere.value);
  if (on) next.add(id);
  else next.delete(id);
  watchedHere.value = next;
  save(KEY, JSON.stringify([...next].slice(-MAX)));
}
