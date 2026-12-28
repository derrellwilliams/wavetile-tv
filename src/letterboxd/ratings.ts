import { signal } from "@preact/signals";

export const movieRatings = signal(new Map<string, { tmdb?: string; rating?: number }>());
