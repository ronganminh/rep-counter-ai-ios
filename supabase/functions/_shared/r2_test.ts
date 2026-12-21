// deno test supabase/functions/_shared/
import { assert, assertEquals } from "./assert.ts";
import {
  createR2,
  presign,
  r2ConfigFromEnv,
  R2Error,
  sha256Hex,
  signHeaders,
  type SigV4Credentials,
  uriEncode,
} from "./r2.ts";
import { FAKE_R2, FakeR2 } from "./r2_fake.ts";

// AWS documentation examples (Signature Version 4, Amazon S3).
const AWS: SigV4Credentials = {
  accessKeyId: "AKIAIOSFODNN7EXAMPLE",
  secretAccessKey: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
  region: "us-east-1",
  service: "s3",
};
const AWS_NOW = new Date("2013-05-24T00:00:00Z");

Deno.test("SigV4 presigned URL: AWS example vector", async () => {
  const url = await presign(AWS, {
    method: "GET",
    host: "examplebucket.s3.amazonaws.com",
    path: "/test.txt",
    expires: 86400,
    now: AWS_NOW,
  });
  assertEquals(
    url,
    "https://examplebucket.s3.amazonaws.com/test.txt" +
      "?X-Amz-Algorithm=AWS4-HMAC-SHA256" +
      "&X-Amz-Credential=AKIAIOSFODNN7EXAMPLE%2F20130524%2Fus-east-1%2Fs3%2Faws4_request" +
      "&X-Amz-Date=20130524T000000Z&X-Amz-Expires=86400&X-Amz-SignedHeaders=host" +
      "&X-Amz-Signature=aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404",
  );
});

Deno.test("SigV4 header auth: AWS GET object example vector", async () => {
  const h = await signHeaders(AWS, {
    method: "GET",
    host: "examplebucket.s3.amazonaws.com",
    path: "/test.txt",
    headers: { range: "bytes=0-9" },
    payloadHash: await sha256Hex(""),
    now: AWS_NOW,
  });
  assertEquals(
    h.authorization,
    "AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, " +
      "SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, " +
      "Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41",
  );
  assertEquals(h["x-amz-date"], "20130524T000000Z");
});

Deno.test("SigV4 header auth: AWS list objects example vector", async () => {
  const h = await signHeaders(AWS, {
    method: "GET",
    host: "examplebucket.s3.amazonaws.com",
    path: "/",
    query: { "max-keys": "2", prefix: "J" },
    payloadHash: await sha256Hex(""),
    now: AWS_NOW,
  });
  assert(
    h.authorization.endsWith(
      "Signature=34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7",
    ),
    h.authorization,
  );
});

Deno.test("uriEncode keeps unreserved characters and slashes", () => {
  assertEquals(uriEncode("a b/c~d$e", true), "a%20b/c~d%24e");
  assertEquals(uriEncode("a/b"), "a%2Fb");
  assertEquals(uriEncode("é"), "%C3%A9");
});

Deno.test("config: null unless all four secrets are set", () => {
  const env = (o: Record<string, string>) => ({ get: (k: string) => o[k] });
  const full = {
    R2_ACCOUNT_ID: FAKE_R2.accountId,
    R2_BUCKET: "b",
    R2_ACCESS_KEY_ID: "k",
    R2_SECRET_ACCESS_KEY: "s",
  };
  assertEquals(r2ConfigFromEnv(env(full)), {
    accountId: FAKE_R2.accountId,
    bucket: "b",
    accessKeyId: "k",
    secretAccessKey: "s",
  });
  for (const k of Object.keys(full)) {
    assertEquals(r2ConfigFromEnv(env({ ...full, [k]: "" })), null, k);
  }
  assertEquals(
    r2ConfigFromEnv(env({ ...full, R2_ACCOUNT_ID: "evil.example.com/x" })),
    null,
  );
});

Deno.test("R2 presigned part URL: path style, signs content-length", async () => {
  const r2 = createR2(FAKE_R2, { now: () => AWS_NOW });
  const url = new URL(
    await r2.presignUrl({
      method: "PUT",
      key: "beta/u/s.mp4",
      query: { partNumber: "3", uploadId: "a&b" },
      expires: 21600,
      signedHeaders: { "content-length": "16777216" },
    }),
  );
  assertEquals(url.host, `${FAKE_R2.accountId}.r2.cloudflarestorage.com`);
  assertEquals(url.pathname, `/${FAKE_R2.bucket}/beta/u/s.mp4`);
  assertEquals(url.searchParams.get("uploadId"), "a&b");
  assertEquals(url.searchParams.get("partNumber"), "3");
  assertEquals(url.searchParams.get("X-Amz-Expires"), "21600");
  assertEquals(
    url.searchParams.get("X-Amz-SignedHeaders"),
    "content-length;host",
  );
  assert(
    url.searchParams.get("X-Amz-Credential")!.endsWith(
      "/20130524/auto/s3/aws4_request",
    ),
  );
  assert(!url.href.includes(FAKE_R2.secretAccessKey));
});

Deno.test("R2 client: multipart round trip, list pages, delete", async () => {
  const fake = new FakeR2();
  const r2 = createR2(FAKE_R2, { fetch: fake.fetch });
  const key = "beta/u/s.mp4";
  const id = await r2.createMultipartUpload(key, "video/mp4");
  assertEquals(id, "up-1&x");
  const e1 = fake.putPart(id, 1, 10);
  const e2 = fake.putPart(id, 2, 10);
  const e3 = fake.putPart(id, 3, 4);
  assertEquals(await r2.listParts(key, id), [
    { n: 1, etag: e1, size: 10 },
    { n: 2, etag: e2, size: 10 },
    { n: 3, etag: e3, size: 4 },
  ]);
  assertEquals(
    await r2.completeMultipartUpload(key, id, [
      { n: 3, etag: e3 },
      { n: 1, etag: e1 },
      { n: 2, etag: e2 },
    ]),
    "ok",
  );
  assertEquals(await r2.headObject(key), 24);
  assertEquals(await r2.listParts(key, id), null);
  assertEquals(await r2.completeMultipartUpload(key, id, []), "gone");
  await r2.putObject("beta/u/s.json", '{"a":1}', "application/json");
  await r2.putObject("beta/u/t.json", "{}", "application/json");
  await r2.putObject("beta/v/x.json", "{}", "application/json");
  assertEquals((await r2.listObjects("beta/u/")).map((o) => o.key), [
    "beta/u/s.json",
    "beta/u/s.mp4",
    "beta/u/t.json",
  ]);
  await r2.deleteObject("beta/u/s.mp4");
  assertEquals(await r2.headObject("beta/u/s.mp4"), null);
  await r2.deleteObject("beta/u/s.mp4"); // already gone: fine
});

Deno.test("R2 client: errors carry the S3 code, never the key", async () => {
  const fake = new FakeR2();
  const r2 = createR2(FAKE_R2, { fetch: fake.fetch });
  const id = await r2.createMultipartUpload("beta/u/s.mp4", "video/mp4");
  fake.putPart(id, 1, 5);
  let err: unknown;
  try {
    await r2.completeMultipartUpload("beta/u/s.mp4", id, [
      { n: 1, etag: '"wrong"' },
    ]);
  } catch (e) {
    err = e;
  }
  assert(err instanceof R2Error);
  assertEquals((err as R2Error).code, "InvalidPart");
  assertEquals((err as R2Error).status, 400);
  assert(!(err as Error).message.includes("beta/"));
});
