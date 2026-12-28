import { useComputed } from "@preact/signals";
import { averages, wantAverage } from "../../letterboxd/average";
import { movieRatings } from "../../letterboxd/ratings";
import { artSrc, cardText, type Art, type Item } from "../../api/items";
import { Icon } from "../../design/components/Icon";
import { token } from "../../design/tokens";
import { useHold } from "../../nav/hold";

export type Shape = "poster" | "thumb" | "person";

interface Props {
  tmdb?: string | undefined;
  shape: Shape;
  art: Art | undefined;
  title: string;
  detail: string;
  onPress: () => void;
  /// Called when OK (or the pointer) is held down; a short press still calls `onPress`.
  onHold?: () => void;
  progress?: number;
  played?: boolean;
  autoFocus?: boolean;
  /// Position in a grid, so the grid can tell which row has focus.
  index?: number;
  /// A ready picture address (a poster kept on the device) used instead of the server's `art`.
  src?: string | null;
}

/// Artwork with a title under it: the thing every shelf and grid is made of. Focus frames the
/// artwork in tan and lifts it slightly. Until the image arrives (or if there is none) the title
/// shows in its place.
export function Card({ tmdb, shape, art, title, detail, onPress, onHold, progress, played, autoFocus, index, src: given }: Props) {
  const press = useHold(onHold, onPress);
  const src = given ?? artSrc(art, token(`--${shape}-w`), token(`--${shape}-h`));
  return (
    <button
      class={`card card-${shape}`}
      type="button"
      onFocus={() => wantAverage(tmdb)}
      data-focusable
      data-autofocus={autoFocus || undefined}
      data-index={index}
      tabIndex={-1}
      {...press}
    >
      <span class="card-art">
        <span class="card-missing">{title}</span>
        {!!src && (
          <img
            class="art"
            src={src}
            alt=""
            loading="lazy"
            decoding="async"
            onLoad={(event) => event.currentTarget.classList.add("is-loaded")}
          />
        )}
        {played && (
          <span class="card-badge">
            <Icon name="check" />
          </span>
        )}
        {progress !== undefined && (
          <span class="card-progress">
            <span style={{ transform: `scaleX(${progress})` }} />
          </span>
        )}
      </span>
      <span class="card-text">
        <span class="card-title">{title}</span>
        <span class="card-detail">{detail}</span>
      </span>
    </button>
  );
}

interface ItemProps {
  item: Item;
  shape: "poster" | "thumb";
  onOpen: (item: Item) => void;
  onHold?: (item: Item) => void;
  autoFocus?: boolean;
  index?: number;
  /// Episode lists inside a show: lead with the episode, not the show's name.
  ownTitle?: boolean;
}

export function ItemCard({ item, shape, onOpen, onHold, autoFocus, index, ownTitle }: ItemProps) {
  // Read the shared signals inside computeds: the card only re-renders when its own values
  // change, not every time any movie's average or rating arrives.
  const tmdb = useComputed(() =>
    item.type === "Movie" ? item.tmdb ?? movieRatings.value.get(item.id)?.tmdb : undefined).value;
  const scores = useComputed(() => {
    if (item.type !== "Movie") return "";
    const score = tmdb ? averages.value.get(tmdb)?.rating : undefined;
    const mine = movieRatings.value.get(item.id)?.rating;
    return [score && `LB ${score.toFixed(1)}`, mine && `You ${mine}`].filter(Boolean).join(" · ");
  }).value;
  const text = ownTitle
    ? { title: item.name, detail: item.episode !== undefined ? `Episode ${item.episode}` : "" }
    : cardText(item);
  return (
    <Card
      shape={shape}
      art={shape === "poster" ? item.poster : (item.thumb ?? item.backdrop)}
      title={text.title}
      tmdb={tmdb}
      detail={[text.detail, scores].filter(Boolean).join(" · ")}
      onPress={() => onOpen(item)}
      onHold={onHold && (() => onHold(item))}
      progress={item.progress}
      played={item.played}
      autoFocus={autoFocus}
      index={index}
    />
  );
}
