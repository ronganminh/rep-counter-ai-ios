// Test-only: an in-memory R2 (S3 API subset) behind a fetch function, for
// the beta-upload and delete-account tests. Checks that every request is
// signed for the right host; signatures themselves are checked against the
// AWS vectors in r2_test.ts.
import type { R2Config } from "./r2.ts";

export const FAKE_R2: R2Config = {
  accountId: "0123456789abcdef0123456789abcdef",
  bucket: "test-bucket",
  accessKeyId: "AKIDTEST",
  secretAccessKey: "test-secret-do-not-log",
};

interface Upload {
  key: string;
  parts: Map<number, { etag: string; size: number }>;
}

export class FakeR2 {
  objects = new Map<string, { body: string; size: number; type: string }>();
  uploads = new Map<string, Upload>();
  calls: string[] = [];
  /** Ops (e.g. "DeleteObject") that answer 500 for the next calls. */
  failing = new Set<string>();
  private seq = 0;

  /** What a client PUT of a part would do (the app's side). */
  putPart(uploadId: string, n: number, size: number): string {
    const u = this.uploads.get(uploadId)!;
    const etag = `"etag-${n}-${size}"`;
    u.parts.set(n, { etag, size });
    return etag;
  }

  fetch: typeof fetch = (input, init) => {
    const url = new URL(String(input));
    const method = init?.method ?? "GET";
    const headers = new Headers(init?.headers);
    if (url.host !== `${FAKE_R2.accountId}.r2.cloudflarestorage.com`) {
      return Promise.resolve(new Response("bad host", { status: 400 }));
    }
    const auth = headers.get("authorization") ?? "";
    if (
      !auth.startsWith(
        `AWS4-HMAC-SHA256 Credential=${FAKE_R2.accessKeyId}/`,
      ) || !auth.includes("/auto/s3/aws4_request")
    ) {
      return Promise.resolve(new Response("unsigned", { status: 403 }));
    }
    const [, bucket, ...rest] = url.pathname.split("/");
    if (bucket !== FAKE_R2.bucket) {
      return Promise.resolve(new Response("NoSuchBucket", { status: 404 }));
    }
    const key = decodeURIComponent(rest.join("/"));
    const q = url.searchParams;
    const op = this.op(method, key, q);
    this.calls.push(op);
    if (this.failing.has(op)) {
      return Promise.resolve(
        new Response("<Error><Code>InternalError</Code></Error>", {
          status: 500,
        }),
      );
    }
    return Promise.resolve(this.handle(op, key, q, String(init?.body ?? "")));
  };

  private op(method: string, key: string, q: URLSearchParams): string {
    if (method === "POST" && q.has("uploads")) return "CreateMultipartUpload";
    if (method === "POST" && q.has("uploadId")) {
      return "CompleteMultipartUpload";
    }
    if (method === "GET" && q.has("uploadId")) return "ListParts";
    if (method === "DELETE" && q.has("uploadId")) return "AbortMultipartUpload";
    if (method === "GET" && !key && q.get("list-type") === "2") {
      return "ListObjectsV2";
    }
    if (method === "HEAD") return "HeadObject";
    if (method === "PUT") return "PutObject";
    if (method === "DELETE") return "DeleteObject";
    return `${method}?`;
  }

  private handle(
    op: string,
    key: string,
    q: URLSearchParams,
    body: string,
  ): Response {
    const noUpload = () =>
      new Response("<Error><Code>NoSuchUpload</Code></Error>", {
        status: 404,
      });
    switch (op) {
      case "CreateMultipartUpload": {
        const id = `up-${++this.seq}&x`;
        this.uploads.set(id, { key, parts: new Map() });
        return new Response(
          `<InitiateMultipartUploadResult><UploadId>${
            id.replace("&", "&amp;")
          }</UploadId></InitiateMultipartUploadResult>`,
        );
      }
      case "ListParts": {
        const u = this.uploads.get(q.get("uploadId")!);
        if (!u || u.key !== key) return noUpload();
        const marker = Number(q.get("part-number-marker") ?? 0);
        const max = Number(q.get("max-parts") ?? 1000);
        const all = [...u.parts.entries()].sort((a, b) => a[0] - b[0])
          .filter(([n]) => n > marker);
        const page = all.slice(0, Math.min(max, 2)); // small pages on purpose
        const truncated = all.length > page.length;
        return new Response(
          `<ListPartsResult><IsTruncated>${truncated}</IsTruncated>` +
            (truncated
              ? `<NextPartNumberMarker>${
                page[page.length - 1][0]
              }</NextPartNumberMarker>`
              : "") +
            page.map(([n, p]) =>
              `<Part><PartNumber>${n}</PartNumber><ETag>${
                p.etag.replace(/"/g, "&quot;")
              }</ETag><Size>${p.size}</Size></Part>`
            ).join("") + "</ListPartsResult>",
        );
      }
      case "CompleteMultipartUpload": {
        const id = q.get("uploadId")!;
        const u = this.uploads.get(id);
        if (!u || u.key !== key) return noUpload();
        const sent = [...body.matchAll(
          /<Part><PartNumber>(\d+)<\/PartNumber><ETag>([^<]*)<\/ETag><\/Part>/g,
        )].map((m) => ({
          n: Number(m[1]),
          etag: m[2].replace(/&quot;/g, '"'),
        }));
        let size = 0;
        for (const [i, p] of sent.entries()) {
          const have = u.parts.get(p.n);
          if (
            !have || have.etag !== p.etag || (i > 0 && sent[i - 1].n >= p.n)
          ) {
            return new Response("<Error><Code>InvalidPart</Code></Error>", {
              status: 400,
            });
          }
          size += have.size;
        }
        this.uploads.delete(id);
        this.objects.set(key, { body: "", size, type: "video/mp4" });
        return new Response("<CompleteMultipartUploadResult/>");
      }
      case "AbortMultipartUpload": {
        if (!this.uploads.delete(q.get("uploadId")!)) return noUpload();
        return new Response(null, { status: 204 });
      }
      case "HeadObject": {
        const o = this.objects.get(key);
        if (!o) return new Response(null, { status: 404 });
        return new Response(null, {
          headers: { "content-length": String(o.size) },
        });
      }
      case "PutObject":
        this.objects.set(key, {
          body,
          size: new TextEncoder().encode(body).length,
          type: "application/json",
        });
        return new Response(null, { status: 200 });
      case "DeleteObject":
        this.objects.delete(key);
        return new Response(null, { status: 204 });
      case "ListObjectsV2": {
        const prefix = q.get("prefix") ?? "";
        const start = Number(q.get("continuation-token") ?? 0);
        const all = [...this.objects.keys()].filter((k) => k.startsWith(prefix))
          .sort();
        const page = all.slice(start, start + 2);
        const truncated = start + 2 < all.length;
        return new Response(
          `<ListBucketResult><IsTruncated>${truncated}</IsTruncated>` +
            (truncated
              ? `<NextContinuationToken>${start + 2}</NextContinuationToken>`
              : "") +
            page.map((k) =>
              `<Contents><Key>${k}</Key><Size>${
                this.objects.get(k)!.size
              }</Size></Contents>`
            ).join("") + "</ListBucketResult>",
        );
      }
    }
    return new Response("unsupported", { status: 400 });
  }
}
