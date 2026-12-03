/// The Letterboxd marks for the whole movie library, for screens that show movies outside the
/// Movies grid (Home's shelves, Search, a detail page's shelves, the hold menu). The library comes
/// from the same cached list the Movies tab uses, so this rarely asks the server.
import type { Session } from "../../api/auth";
import { everything } from "../../api/library";
import { useResource } from "../../data/resource";
import { useMarks } from "../../letterboxd/marks";
import type { Marks } from "../library/arrange";

const allMovies = (session: Session) => everything(session, "Movie");

export function useLibraryMarks(): Marks {
  const library = useResource("all:Movie", allMovies);
  return useMarks(library.data);
}
