import http from "node:http"; import fs from "node:fs"; import path from "node:path";
const raiz = process.argv[2];
http.createServer((q, r) => {
  const f = path.join(raiz, path.basename(new URL(q.url, "http://x").pathname));
  if (!fs.existsSync(f)) { console.log("404", q.url); r.writeHead(404).end(); return; }
  const t = fs.statSync(f).size, m = /^bytes=(\d+)-(\d*)$/.exec(q.headers.range ?? "");
  console.log(q.method, q.url, q.headers.range?.slice(0, 60) ?? "");
  if (m) { const a = +m[1], b = m[2] ? +m[2] : t - 1; r.writeHead(206, { "content-range": `bytes ${a}-${b}/${t}`, "content-length": b - a + 1 }); fs.createReadStream(f, { start: a, end: b }).pipe(r); }
  else { r.writeHead(200, { "content-length": t }); fs.createReadStream(f).pipe(r); }
}).listen(8099, "127.0.0.1");
