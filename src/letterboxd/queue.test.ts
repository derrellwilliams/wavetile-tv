import { expect, it, vi } from "vitest";
import { film } from "../platform/letterboxd";
import { averages, setLibraryIds, wantAverage } from "./average";

vi.mock("../platform/letterboxd", () => ({ film: vi.fn() }));

it("retains the last score, spaces lookups, and respects a rate limit", async () => {
  vi.useFakeTimers();
  const day = 86400000;
  const stale = { rating: 4, count: 100, at: Date.now() - 31 * day };
  averages.value = new Map([["1", stale]]);
  vi.mocked(film)
    .mockResolvedValueOnce({ status: 200, rating: null, count: null })
    .mockResolvedValueOnce({ status: 429, rating: null, count: null });
  try {
    setLibraryIds(["1", "2", "3"]);
    await vi.advanceTimersByTimeAsync(0);
    expect(averages.value.get("1")?.rating).toBe(4);
    wantAverage("3");
    await vi.advanceTimersByTimeAsync(3999);
    expect(film).toHaveBeenCalledTimes(1);
    await vi.advanceTimersByTimeAsync(1);
    expect(film).toHaveBeenLastCalledWith(3);
    wantAverage("2");
    await vi.advanceTimersByTimeAsync(day - 1);
    expect(film).toHaveBeenCalledTimes(2);
  } finally {
    setLibraryIds([]);
    vi.useRealTimers();
  }
});
