import { useState } from "preact/hooks";
import type { Item } from "../../api/items";
import { clearProgress, item as fetchItem, setFavorite, setPlayed } from "../../api/library";
import { session } from "../../api/session";
import { Menu, type Option } from "../../design/components/Menu";
import { refreshAll, useResource } from "../../data/resource";
import { setWatchedHere, watchedHere } from "../../letterboxd/watchedHere";
import { watched, type Marks } from "../library/arrange";
import { dismiss, undismiss } from "./dismissed";
import { useLibraryMarks } from "./watched";

async function removeFromContinue(item: Item, played = false): Promise<void> {
  const current = session.value;
  if (!current) return;
  dismiss(item.id);
  // A movie counts as watched at once, even while Letterboxd decides what is watched.
  const movie = played && item.type === "Movie";
  if (movie) setWatchedHere(item.id, true);
  try {
    if (played) await setPlayed(current, item.id, true);
    else await clearProgress(current, item.id);
    refreshAll();
  } catch {
    undismiss(item.id);
    if (movie) setWatchedHere(item.id, false);
  }
}

/// Marks it watched or not. A show or season marks every episode in it.
async function markWatched(item: Item, on: boolean): Promise<void> {
  if (on) return removeFromContinue(item, true);
  const current = session.value;
  if (!current) return;
  const here = watchedHere.value.has(item.id);
  setWatchedHere(item.id, false);
  try {
    await setPlayed(current, item.id, false);
    refreshAll();
  } catch {
    if (here) setWatchedHere(item.id, true);
  }
}

/// Whether it counts as watched: by the Letterboxd log (and this app's own list) for a movie once
/// a log is loaded, else by Jellyfin.
const isWatched = (item: Item, marks: Marks) =>
  item.type === "Movie" && marks.size > 0 ? watched(item, marks) : item.played || (item.type === "Movie" && watchedHere.value.has(item.id));

/// A movie Letterboxd says was watched can't be unwatched here: the log decides, as on its page.
const lockedByLog = (item: Item, marks: Marks) => item.type === "Movie" && !!marks.get(item.id)?.watched && !watchedHere.value.has(item.id);

const WATCHABLE: ReadonlySet<Item["type"]> = new Set(["Movie", "Episode", "Season", "Series"]);

async function toggleFavorite(id: string, on: boolean): Promise<void> {
  const current = session.value;
  if (!current) return;
  try {
    await setFavorite(current, id, on);
    refreshAll();
  } catch {
    // The card keeps its old state; nothing was changed.
  }
}

/// Hold OK on a card or the spotlight (or a finger on the spotlight's picture): `ask(item)` opens
/// a drawer to add or remove it from Favorites or mark it watched or unwatched (a show or season:
/// every episode). Something in Continue Watching (`ask(item, true)`) can also be removed without
/// marking it watched. An episode's favorite is its
/// show. Render `menu` outside any scrolling container.
export function useItemMenu() {
  const [asking, setAsking] = useState<{ item: Item; continuing: boolean } | null>(null);
  const item = asking?.item;
  // Favorites are kept for the show, so an episode needs its show's own state.
  const seriesId = item?.type === "Episode" ? item.seriesId : undefined;
  const series = useResource(seriesId ? `item:${seriesId}` : null, (current) => fetchItem(current, seriesId!));
  const marks = useLibraryMarks();

  let menu = null;
  if (asking && item) {
    const target = seriesId ? series.data : item;
    const options: Option[] = [];
    if (target) {
      const name = item.seriesName ?? item.name;
      options.push({ id: "favorite", label: target.favorite ? `Remove ${name} from Favorites` : `Add ${name} to Favorites` });
    }
    // Read once, so the label and what OK does can't disagree.
    const seen = isWatched(item, marks);
    if (WATCHABLE.has(item.type) && !(seen && lockedByLog(item, marks))) options.push({ id: "played", label: seen ? "Mark as unwatched" : "Mark as watched" });
    if (asking.continuing) options.push({ id: "continue", label: "Remove from Continue Watching" });
    // Wait for the show's own state before opening, so the drawer never opens empty.
    if (options.length)
      menu = (
        <Menu
          title={item.seriesName ?? item.name}
          options={options}
          value=""
          onPick={(id) => {
            if (id === "played") void markWatched(item, !seen);
            else if (id === "continue") void removeFromContinue(item);
            else if (target) void toggleFavorite(target.id, !target.favorite);
          }}
          onClose={() => setAsking(null)}
        />
      );
  }
  return { ask: (found: Item, continuing = false) => setAsking({ item: found, continuing }), menu };
}
