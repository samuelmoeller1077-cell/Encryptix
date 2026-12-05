// Tiny read-only static file server for the standalone web KeyPanel.
// Serves files from one directory, never above it. GET only, no directory listing.

import { createReadStream, statSync } from "node:fs";
import { normalize, resolve, sep } from "node:path";
import type { ServerResponse } from "node:http";

const TYPES: Record<string, string> = {
  ".html": "text/html; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".ico": "image/x-icon",
  ".woff2": "font/woff2",
  ".txt": "text/plain; charset=utf-8",
};

/** Serves urlPath from rootDir. Returns true when a file was sent. */
export function serveStatic(res: ServerResponse, rootDir: string, urlPath: string): boolean {
  let rel = decodeURIComponent(urlPath);
  if (rel.includes("\0")) return false;
  if (rel === "/" || rel === "") rel = "/index.html";
  // normalize and keep the result strictly inside rootDir
  const full = resolve(rootDir, "." + normalize(rel));
  const root = resolve(rootDir);
  if (full !== root && !full.startsWith(root + sep)) return false;

  const stat = statSync(full, { throwIfNoEntry: false });
  if (!stat || !stat.isFile()) return false;

  const ext = full.slice(full.lastIndexOf(".")).toLowerCase();
  res.writeHead(200, {
    "Content-Type": TYPES[ext] ?? "application/octet-stream",
    "Content-Length": stat.size,
    "Cache-Control": ext === ".html" ? "no-store" : "public, max-age=300",
    "X-Content-Type-Options": "nosniff",
  });
  createReadStream(full).pipe(res);
  return true;
}
