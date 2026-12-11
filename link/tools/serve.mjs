// The page on this machine, as the server gives it:  node link/tools/serve.mjs [port]
// Every /<address> answers index.html, /_/… the files (Caddy does the same with try_files on the real host).
// Open http://127.0.0.1:8377/<address>?relay=ws://127.0.0.1:<port>#i=<invite> to use a relay on this machine
// (the page takes ?relay= only on localhost, and only for 127.0.0.1 / localhost).
import { createReadStream, existsSync, statSync } from 'node:fs';
import { createServer } from 'node:http';
import { extname, join, normalize } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(fileURLToPath(new URL('.', import.meta.url)), '..');
const port = +(process.argv[2] || 8377);
const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8', '.svg': 'image/svg+xml', '.png': 'image/png', '.ttf': 'font/ttf', '.txt': 'text/plain; charset=utf-8',
  '.webmanifest': 'application/manifest+json', '.json': 'application/json' };

createServer((req, res) => {
  const path = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  let file = join(root, 'index.html');
  if (path.startsWith('/_/')) {
    file = normalize(join(root, path));
    if (!file.startsWith(join(root, '_')) || !existsSync(file) || !statSync(file).isFile()) { res.writeHead(404); return res.end('not found'); }
  }
  res.writeHead(200, { 'content-type': types[extname(file)] || 'application/octet-stream', 'cache-control': 'no-store' });
  createReadStream(file).pipe(res);
}).listen(port, '127.0.0.1', () => console.log(`TMSP Link on http://127.0.0.1:${port}/<address>`));
