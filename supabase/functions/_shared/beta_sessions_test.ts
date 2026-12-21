// deno test supabase/functions/_shared/
import { assertEquals } from "./assert.ts";
import { deleteUserBetaObjects } from "./beta_sessions.ts";
import { createR2, R2Error } from "./r2.ts";
import { FAKE_R2, FakeR2 } from "./r2_fake.ts";

const U1 = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const U2 = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";

Deno.test("deleteUserBetaObjects: own folder only, uploads aborted", async () => {
  const fake = new FakeR2();
  const r2 = createR2(FAKE_R2, { fetch: fake.fetch });
  for (const k of ["s1.mp4", "s1.json", "s2.mp4", "s2.json", "s3.json"]) {
    await r2.putObject(`beta/${U1}/${k}`, "x", "video/mp4");
  }
  await r2.putObject(`beta/${U2}/s9.mp4`, "x", "video/mp4");
  const uploadId = await r2.createMultipartUpload(
    `beta/${U1}/s4.mp4`,
    "video/mp4",
  );
  const sessions = await deleteUserBetaObjects(r2, U1, [
    {
      id: "s4",
      object_key: `beta/${U1}/s4.mp4`,
      upload_id: uploadId,
      status: "uploading",
    },
    {
      id: "s1",
      object_key: `beta/${U1}/s1.mp4`,
      upload_id: "old",
      status: "complete",
    },
  ]);
  assertEquals([...sessions].sort(), ["s1", "s2", "s3", "s4"]);
  assertEquals([...fake.objects.keys()], [`beta/${U2}/s9.mp4`]);
  assertEquals(fake.uploads.size, 0);
});

Deno.test("deleteUserBetaObjects: R2 failure throws, bad user id refused", async () => {
  const fake = new FakeR2();
  const r2 = createR2(FAKE_R2, { fetch: fake.fetch });
  await r2.putObject(`beta/${U1}/s1.mp4`, "x", "video/mp4");
  fake.failing.add("DeleteObject");
  let err: unknown;
  try {
    await deleteUserBetaObjects(r2, U1, []);
  } catch (e) {
    err = e;
  }
  assertEquals(err instanceof R2Error, true);
  err = null;
  try {
    await deleteUserBetaObjects(r2, "", []);
  } catch (e) {
    err = e;
  }
  assertEquals(err instanceof Error, true);
  assertEquals(fake.calls.filter((c) => c === "ListObjectsV2").length, 1);
});
