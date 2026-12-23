import { createReadStream, existsSync, readFileSync, statSync } from 'node:fs';
import type { Stats } from 'node:fs';
import { createServer } from 'node:http';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { homedir } from 'node:os';
import { dirname, extname, join, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { deviceDirectory } from './devices.ts';
import { attachRooms } from './rooms.ts';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const DIST = resolve(process.env.CITYSCAPE_DIST || join(ROOT, 'dist'));

// Load only CITYSCAPE_* and GEMINI_* from an optional local .env without
// overriding explicit environment variables or exposing them to the client.
function loadServerEnv(file: string): void {
  if (!existsSync(file)) return;
  for (const raw of readFileSync(file, 'utf8').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const eq = line.indexOf('=');
    if (eq <= 0) continue;
    const key = line.slice(0, eq).trim();
    if (!key.startsWith('CITYSCAPE_') && !key.startsWith('GEMINI_')) continue;
    if (process.env[key] !== undefined) continue;
    let val = line.slice(eq + 1).trim();
    if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
      val = val.slice(1, -1);
    }
    process.env[key] = val;
  }
}

const MIME: Record<string, string> = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.woff2': 'font/woff2',
  '.woff': 'font/woff',
  '.mp3': 'audio/mpeg',
  '.ogg': 'audio/ogg',
  '.wav': 'audio/wav',
  '.ico': 'image/x-icon',
};

function cacheHeader(urlPath: string): string {
  if (urlPath.startsWith('/assets/')) return 'public, max-age=31536000, immutable';
  if (
    urlPath.startsWith('/music/') ||
    urlPath.startsWith('/sounds/') ||
    urlPath.startsWith('/materials/') ||
    urlPath.startsWith('/textures/')
  ) {
    return 'public, max-age=86400';
  }
  return 'no-cache';
}

function sendFile(
  req: IncomingMessage,
  res: ServerResponse,
  filePath: string,
  urlPath: string,
  stat: Stats,
): void {
  const type = MIME[extname(filePath).toLowerCase()] || 'application/octet-stream';
  const headers = {
    'Content-Type': type,
    'Cache-Control': cacheHeader(urlPath),
    'Accept-Ranges': 'bytes',
    'X-Content-Type-Options': 'nosniff',
  };
  const range = req.headers.range;
  if (range) {
    const match = /^bytes=(\d*)-(\d*)$/.exec(range.trim());
    if (!match || (match[1] === '' && match[2] === '')) {
      res.writeHead(416, { 'Content-Range': `bytes */${stat.size}` });
      res.end();
      return;
    }
    let start = match[1] === '' ? Math.max(0, stat.size - Number(match[2])) : Number(match[1]);
    let end = match[1] === '' || match[2] === '' ? stat.size - 1 : Number(match[2]);
    if (
      !Number.isSafeInteger(start) ||
      !Number.isSafeInteger(end) ||
      start > end ||
      start >= stat.size
    ) {
      res.writeHead(416, { 'Content-Range': `bytes */${stat.size}` });
      res.end();
      return;
    }
    end = Math.min(end, stat.size - 1);
    res.writeHead(206, {
      ...headers,
      'Content-Range': `bytes ${start}-${end}/${stat.size}`,
      'Content-Length': end - start + 1,
    });
    if (req.method === 'HEAD') {
      res.end();
      return;
    }
    createReadStream(filePath, { start, end }).pipe(res);
    return;
  }
  res.writeHead(200, { ...headers, 'Content-Length': stat.size });
  if (req.method === 'HEAD') {
    res.end();
    return;
  }
  createReadStream(filePath).pipe(res);
}

export interface StartServerOptions {
  distDir?: string;
  host?: string;
  port?: number;
  awayDirectory?: string;
  deviceDirectory?: string;
}

export function startServer(options: StartServerOptions = {}) {
  loadServerEnv(join(ROOT, '.env.local'));
  loadServerEnv(join(ROOT, '.env'));
  const distDir = resolve(options.distDir || DIST);
  const host = options.host ?? process.env.HOST ?? '0.0.0.0';
  const port = Number(options.port ?? process.env.PORT ?? 4186);

  const server = createServer((req, res) => {
    if (req.method !== 'GET' && req.method !== 'HEAD') {
      res.writeHead(405, { Allow: 'GET, HEAD' });
      res.end();
      return;
    }
    let pathname;
    try {
      pathname = decodeURIComponent(new URL(req.url || '/', 'http://localhost').pathname);
    } catch {
      res.writeHead(400);
      res.end('Bad request');
      return;
    }
    if (pathname === '/healthz') {
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(req.method === 'HEAD' ? undefined : '{"ok":true}\n');
      return;
    }
    if (pathname.includes('\0')) {
      res.writeHead(400);
      res.end('Bad request');
      return;
    }
    const rel = pathname === '/' ? 'index.html' : pathname.replace(/^\/+/, '');
    const candidate = resolve(distDir, rel);
    if (candidate !== distDir && !candidate.startsWith(distDir + sep)) {
      res.writeHead(403);
      res.end('Forbidden');
      return;
    }
    let stat;
    try {
      stat = statSync(candidate);
    } catch {
      res.writeHead(404);
      res.end('Not found');
      return;
    }
    if (!stat.isFile()) {
      res.writeHead(404);
      res.end('Not found');
      return;
    }
    sendFile(req, res, candidate, pathname, stat);
  });

  const apiKey = process.env.GEMINI_API_KEY;
  const model = process.env.GEMINI_MODEL;
  const rooms = attachRooms(server, {
    awayDirectory: options.awayDirectory || join(homedir(), '.local', 'state', 'cityscape', 'prod'),
    apiKey,
    model,
    deviceDirectory: options.deviceDirectory || deviceDirectory,
    enabled: process.env.CITYSCAPE_ENABLE_GEMINI === '1' && !!apiKey && !!model,
  });
  server.once('close', () => rooms.close());

  server.listen(port, host, () => {
    const addr = server.address();
    const shown = typeof addr === 'object' && addr ? addr.port : port;
    console.log(`Zoneborough listening on http://${host}:${shown}`);
  });
  return { server, rooms };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const { server, rooms } = startServer();
  const shutdown = () => {
    rooms.close();
    server.close(() => process.exit(0));
    setTimeout(() => process.exit(0), 2000).unref();
  };
  process.once('SIGINT', shutdown);
  process.once('SIGTERM', shutdown);
}
