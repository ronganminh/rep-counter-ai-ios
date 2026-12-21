import { assertEquals } from "./assert.ts";
import { buildDemoDocs, demoSyncRows, localToday } from "./demo_seed.ts";
import fixture from "../../contracts/demo_seed_docs.json" with {
  type: "json",
};

Deno.test("demo docs equal seed_demo_accounts.py (fixture)", () => {
  for (const c of fixture.cases) {
    assertEquals(
      buildDemoDocs(c.today, new Date(c.now), fixture.timezone),
      c.docs,
      c.today,
    );
  }
});

Deno.test("local today and sync rows", () => {
  // 03:00 UTC on Dec 21 is still Dec 20 in Los Angeles.
  assertEquals(localToday(new Date("2026-12-21T03:00:00Z")), "2026-12-20");
  assertEquals(localToday(new Date("2026-12-21T09:00:00Z")), "2026-12-21");
  const now = new Date("2026-12-21T12:00:00Z");
  const rows = demoSyncRows(buildDemoDocs("2026-12-21", now), now);
  assertEquals(rows.workouts.length, 5);
  assertEquals(rows.workouts[0].client_id, "demo-w1");
  assertEquals(rows.plans[0].plan_id, "demo-plan");
});
