// Cloudflare R2 through its S3 API, signed with AWS Signature Version 4
// (WebCrypto only, no npm or remote imports). Used by beta-upload and
// delete-account for the beta session bucket (L-D72).
//
// R2: region "auto", service "s3", path-style URLs
//   https://<account>.r2.cloudflarestorage.com/<bucket>/<key>
// The signer itself is generic (host, region, path) so it reproduces the
// AWS documentation vectors (r2_test.ts).
//
// Config comes from the Edge Function secrets R2_ACCOUNT_ID, R2_BUCKET,
// R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY. Never log them, the signatures or
// presigned URLs.

export interface R2Config {
  accountId: string;
  bucket: string;
  accessKeyId: string;
  secretAccessKey: string;
}

export interface EnvLike {
  get(name: string): string | undefined;
}

/** The R2 config, or null when any secret is missing (e.g. production). */
export function r2ConfigFromEnv(env: EnvLike): R2Config | null {
  const accountId = env.get("R2_ACCOUNT_ID")?.trim();
  const bucket = env.get("R2_BUCKET")?.trim();
  const accessKeyId = env.get("R2_ACCESS_KEY_ID")?.trim();
  const secretAccessKey = env.get("R2_SECRET_ACCESS_KEY")?.trim();
  if (!accountId || !bucket || !accessKeyId || !secretAccessKey) return null;
  if (!/^[0-9a-f]{32}$/.test(accountId)) return null;
  return { accountId, bucket, accessKeyId, secretAccessKey };
}

// ---------------------------------------------------------------- SigV4 ---

export interface SigV4Credentials {
  accessKeyId: string;
  secretAccessKey: string;
  region: string;
  service: string;
}

export const UNSIGNED_PAYLOAD = "UNSIGNED-PAYLOAD";
const ALGORITHM = "AWS4-HMAC-SHA256";
const te = new TextEncoder();

const hex = (buf: ArrayBuffer | Uint8Array) =>
  Array.from(new Uint8Array(buf), (b) => b.toString(16).padStart(2, "0"))
    .join("");

export async function sha256Hex(data: string | Uint8Array): Promise<string> {
  const bytes = typeof data === "string" ? te.encode(data) : data;
  return hex(
    await crypto.subtle.digest("SHA-256", bytes as Uint8Array<ArrayBuffer>),
  );
}

async function hmac(
  key: Uint8Array | ArrayBuffer,
  data: string,
): Promise<ArrayBuffer> {
  const k = await crypto.subtle.importKey(
    "raw",
    key as Uint8Array<ArrayBuffer>,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  return crypto.subtle.sign("HMAC", k, te.encode(data));
}

/** RFC 3986 encoding as SigV4 wants it (slashes kept when [keepSlash]). */
export function uriEncode(s: string, keepSlash = false): string {
  let out = "";
  for (const byte of te.encode(s)) {
    const c = String.fromCharCode(byte);
    if (/[A-Za-z0-9\-._~]/.test(c) || (keepSlash && c === "/")) out += c;
    else out += "%" + byte.toString(16).toUpperCase().padStart(2, "0");
  }
  return out;
}

/** 20130524T000000Z */
export const amzDate = (d: Date) =>
  d.toISOString().replace(/[-:]/g, "").replace(/\.\d{3}/, "");

function canonicalQuery(query: Record<string, string>): string {
  return Object.entries(query)
    .map(([k, v]) => [uriEncode(k), uriEncode(v)])
    .sort(([a, x], [b, y]) =>
      a < b ? -1 : a > b ? 1 : x < y ? -1 : x > y ? 1 : 0
    )
    .map(([k, v]) => `${k}=${v}`)
    .join("&");
}

async function signature(
  cred: SigV4Credentials,
  date: string,
  canonicalRequest: string,
): Promise<{ signature: string; scope: string }> {
  const day = date.slice(0, 8);
  const scope = `${day}/${cred.region}/${cred.service}/aws4_request`;
  const toSign = [
    ALGORITHM,
    date,
    scope,
    await sha256Hex(canonicalRequest),
  ].join("\n");
  let key = await hmac(te.encode(`AWS4${cred.secretAccessKey}`), day);
  key = await hmac(key, cred.region);
  key = await hmac(key, cred.service);
  key = await hmac(key, "aws4_request");
  return { signature: hex(await hmac(key, toSign)), scope };
}

export interface SignInput {
  method: string;
  host: string;
  /** Raw (unencoded) absolute path, e.g. "/bucket/beta/a/b.mp4". */
  path: string;
  query?: Record<string, string>;
  /** Extra headers to sign besides host (lowercase names). */
  headers?: Record<string, string>;
  now: Date;
}

/**
 * Query-string authentication (presigned URL). Signs host plus [headers]
 * (e.g. content-length, so the client must send exactly that value) with an
 * unsigned payload.
 */
export async function presign(
  cred: SigV4Credentials,
  input: SignInput & { expires: number },
): Promise<string> {
  const date = amzDate(input.now);
  const headers: Record<string, string> = { host: input.host };
  for (const [k, v] of Object.entries(input.headers ?? {})) {
    headers[k.toLowerCase()] = v;
  }
  const names = Object.keys(headers).sort();
  const signedHeaders = names.join(";");
  const scope = `${
    date.slice(0, 8)
  }/${cred.region}/${cred.service}/aws4_request`;
  const query: Record<string, string> = {
    ...(input.query ?? {}),
    "X-Amz-Algorithm": ALGORITHM,
    "X-Amz-Credential": `${cred.accessKeyId}/${scope}`,
    "X-Amz-Date": date,
    "X-Amz-Expires": String(input.expires),
    "X-Amz-SignedHeaders": signedHeaders,
  };
  const canonicalPath = uriEncode(input.path, true);
  const cq = canonicalQuery(query);
  const canonicalRequest = [
    input.method,
    canonicalPath,
    cq,
    names.map((n) => `${n}:${headers[n].trim()}\n`).join(""),
    signedHeaders,
    UNSIGNED_PAYLOAD,
  ].join("\n");
  const sig = await signature(cred, date, canonicalRequest);
  return `https://${input.host}${canonicalPath}?${cq}&X-Amz-Signature=${sig.signature}`;
}

/**
 * Header authentication. Returns the headers to send (x-amz-date,
 * x-amz-content-sha256, authorization, plus the given ones). [payloadHash] is
 * the hex sha256 of the body or UNSIGNED-PAYLOAD.
 */
export async function signHeaders(
  cred: SigV4Credentials,
  input: SignInput & { payloadHash: string },
): Promise<Record<string, string>> {
  const date = amzDate(input.now);
  const headers: Record<string, string> = {
    host: input.host,
    "x-amz-content-sha256": input.payloadHash,
    "x-amz-date": date,
  };
  for (const [k, v] of Object.entries(input.headers ?? {})) {
    headers[k.toLowerCase()] = v;
  }
  const names = Object.keys(headers).sort();
  const signedHeaders = names.join(";");
  const canonicalRequest = [
    input.method,
    uriEncode(input.path, true),
    canonicalQuery(input.query ?? {}),
    names.map((n) => `${n}:${headers[n].trim().replace(/\s+/g, " ")}\n`)
      .join(""),
    signedHeaders,
    input.payloadHash,
  ].join("\n");
  const sig = await signature(cred, date, canonicalRequest);
  const out = { ...headers };
  delete (out as Record<string, string | undefined>).host;
  out.authorization =
    `${ALGORITHM} Credential=${cred.accessKeyId}/${sig.scope}, ` +
    `SignedHeaders=${signedHeaders}, Signature=${sig.signature}`;
  return out;
}

// ------------------------------------------------------------------- R2 ---

export class R2Error extends Error {
  constructor(
    readonly op: string,
    readonly status: number,
    readonly code: string | null,
  ) {
    // Never the URL, key or body: only what failed and how.
    super(`r2 ${op} failed: ${status}${code ? ` ${code}` : ""}`);
  }
}

export interface R2Deps {
  fetch?: typeof fetch;
  now?: () => Date;
}

export interface R2Part {
  n: number;
  etag: string;
  size: number;
}

export interface R2Object {
  key: string;
  size: number;
}

/** Text of the first <tag>…</tag> in [xml], entities decoded. */
export function xmlText(xml: string, tag: string): string | null {
  const m = new RegExp(`<${tag}>([\\s\\S]*?)</${tag}>`).exec(xml);
  return m ? xmlDecode(m[1]) : null;
}

function xmlBlocks(xml: string, tag: string): string[] {
  return [...xml.matchAll(new RegExp(`<${tag}>([\\s\\S]*?)</${tag}>`, "g"))]
    .map((m) => m[1]);
}

const xmlDecode = (s: string) =>
  s.replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">").replace(
      /&#(\d+);/g,
      (_, d) => String.fromCharCode(+d),
    )
    .replace(/&amp;/g, "&");

const xmlEncode = (s: string) =>
  s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;").replace(/'/g, "&apos;");

export function createR2(cfg: R2Config, deps: R2Deps = {}) {
  const fetchFn = deps.fetch ?? fetch;
  const now = deps.now ?? (() => new Date());
  const host = `${cfg.accountId}.r2.cloudflarestorage.com`;
  const cred: SigV4Credentials = {
    accessKeyId: cfg.accessKeyId,
    secretAccessKey: cfg.secretAccessKey,
    region: "auto",
    service: "s3",
  };
  const pathOf = (key: string) => `/${cfg.bucket}${key ? `/${key}` : ""}`;

  /** A presigned URL for [key] (query-string auth, unsigned payload). */
  function presignUrl(opts: {
    method: string;
    key: string;
    query?: Record<string, string>;
    expires: number;
    signedHeaders?: Record<string, string>;
  }): Promise<string> {
    return presign(cred, {
      method: opts.method,
      host,
      path: pathOf(opts.key),
      query: opts.query,
      headers: opts.signedHeaders,
      expires: opts.expires,
      now: now(),
    });
  }

  /** A header-signed request to the bucket ([key] "" = the bucket). */
  async function r2Fetch(
    method: string,
    key: string,
    opts: {
      query?: Record<string, string>;
      body?: string;
      headers?: Record<string, string>;
    } = {},
  ): Promise<Response> {
    const payloadHash = opts.body === undefined
      ? await sha256Hex("")
      : await sha256Hex(opts.body);
    const headers = await signHeaders(cred, {
      method,
      host,
      path: pathOf(key),
      query: opts.query,
      headers: opts.headers,
      payloadHash,
      now: now(),
    });
    const cq = canonicalQuery(opts.query ?? {});
    return fetchFn(
      `https://${host}${uriEncode(pathOf(key), true)}${cq ? `?${cq}` : ""}`,
      { method, headers, body: opts.body },
    );
  }

  async function fail(op: string, res: Response): Promise<never> {
    const text = await res.text().catch(() => "");
    throw new R2Error(op, res.status, xmlText(text, "Code"));
  }

  return {
    presignUrl,
    r2Fetch,

    async createMultipartUpload(key: string, contentType: string) {
      const res = await r2Fetch("POST", key, {
        query: { uploads: "" },
        headers: { "content-type": contentType },
      });
      if (!res.ok) return fail("create_multipart", res);
      const id = xmlText(await res.text(), "UploadId");
      if (!id) throw new R2Error("create_multipart", res.status, "NoUploadId");
      return id;
    },

    /** Parts R2 already has, ascending; null when the upload is gone. */
    async listParts(key: string, uploadId: string): Promise<R2Part[] | null> {
      const parts: R2Part[] = [];
      let marker = "";
      for (let page = 0; page < 10_000; page++) {
        const query: Record<string, string> = {
          uploadId,
          "max-parts": "1000",
        };
        if (marker) query["part-number-marker"] = marker;
        const res = await r2Fetch("GET", key, { query });
        if (res.status === 404) {
          await res.body?.cancel();
          return null;
        }
        if (!res.ok) return fail("list_parts", res);
        const xml = await res.text();
        for (const p of xmlBlocks(xml, "Part")) {
          parts.push({
            n: Number(xmlText(p, "PartNumber")),
            etag: xmlText(p, "ETag") ?? "",
            size: Number(xmlText(p, "Size")),
          });
        }
        if (xmlText(xml, "IsTruncated") !== "true") break;
        marker = xmlText(xml, "NextPartNumberMarker") ?? "";
        if (!marker) break;
      }
      return parts.sort((a, b) => a.n - b.n);
    },

    /** "ok", or "gone" when R2 no longer knows the upload (NoSuchUpload). */
    async completeMultipartUpload(
      key: string,
      uploadId: string,
      parts: { n: number; etag: string }[],
    ): Promise<"ok" | "gone"> {
      const body = "<CompleteMultipartUpload>" +
        [...parts].sort((a, b) => a.n - b.n).map((p) =>
          `<Part><PartNumber>${p.n}</PartNumber><ETag>${
            xmlEncode(p.etag)
          }</ETag></Part>`
        ).join("") + "</CompleteMultipartUpload>";
      const res = await r2Fetch("POST", key, {
        query: { uploadId },
        body,
        headers: { "content-type": "application/xml" },
      });
      if (res.status === 404) {
        const text = await res.text();
        if (xmlText(text, "Code") === "NoSuchUpload") return "gone";
        throw new R2Error("complete_multipart", 404, xmlText(text, "Code"));
      }
      if (!res.ok) return fail("complete_multipart", res);
      // S3 can answer 200 with an <Error> body.
      const text = await res.text();
      if (/<Error>/.test(text)) {
        throw new R2Error("complete_multipart", 200, xmlText(text, "Code"));
      }
      return "ok";
    },

    async abortMultipartUpload(key: string, uploadId: string) {
      const res = await r2Fetch("DELETE", key, { query: { uploadId } });
      // 404 NoSuchUpload: already gone, which is what we want.
      if (!res.ok && res.status !== 404) return fail("abort_multipart", res);
      await res.body?.cancel();
    },

    /** Object size, or null when there is no such object. */
    async headObject(key: string): Promise<number | null> {
      const res = await r2Fetch("HEAD", key);
      await res.body?.cancel();
      if (res.status === 404) return null;
      if (!res.ok) throw new R2Error("head_object", res.status, null);
      return Number(res.headers.get("content-length"));
    },

    async putObject(key: string, body: string, contentType: string) {
      const res = await r2Fetch("PUT", key, {
        body,
        headers: { "content-type": contentType },
      });
      if (!res.ok) return fail("put_object", res);
      await res.body?.cancel();
    },

    /** Every object under [prefix] (all pages). */
    async listObjects(prefix: string): Promise<R2Object[]> {
      const out: R2Object[] = [];
      let token = "";
      for (let page = 0; page < 100; page++) {
        const query: Record<string, string> = { "list-type": "2", prefix };
        if (token) query["continuation-token"] = token;
        const res = await r2Fetch("GET", "", { query });
        if (!res.ok) return fail("list_objects", res);
        const xml = await res.text();
        for (const c of xmlBlocks(xml, "Contents")) {
          const key = xmlText(c, "Key");
          if (key) out.push({ key, size: Number(xmlText(c, "Size")) });
        }
        if (xmlText(xml, "IsTruncated") !== "true") break;
        token = xmlText(xml, "NextContinuationToken") ?? "";
        if (!token) break;
      }
      return out;
    },

    async deleteObject(key: string) {
      const res = await r2Fetch("DELETE", key);
      if (!res.ok && res.status !== 404) return fail("delete_object", res);
      await res.body?.cancel();
    },
  };
}

export type R2Client = ReturnType<typeof createR2>;
