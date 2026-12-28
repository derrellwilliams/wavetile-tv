import { expect, it } from "vitest";
import { readPersonal } from "./shared";

it("only uses valid TMDB IDs and half-star ratings from Jellyfin", () => {
  expect([...readPersonal('{"42":4.5,"3":0,"4":3.1,"xyz":4,"5":"5"}')]).toEqual([["42", 4.5]]);
  expect(readPersonal("{").size).toBe(0);
});
