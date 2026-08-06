/**
 * Quick health check for local dev servers.
 */
const http = require('http');

const TARGETS = [
  { name: 'Consumer web', url: 'http://127.0.0.1:3000' },
  { name: 'Admin panel', url: 'http://127.0.0.1:3001' },
];

function check(url) {
  return new Promise((resolve) => {
    const req = http.get(url, (res) => {
      res.resume();
      resolve({ ok: res.statusCode >= 200 && res.statusCode < 500, status: res.statusCode });
    });
    req.on('error', () => resolve({ ok: false, status: 0 }));
    req.setTimeout(8000, () => {
      req.destroy();
      resolve({ ok: false, status: 0 });
    });
  });
}

(async () => {
  let allOk = true;
  for (const target of TARGETS) {
    const result = await check(target.url);
    if (result.ok) {
      console.log(`OK  ${target.name} — ${target.url} (${result.status})`);
    } else {
      allOk = false;
      console.log(`FAIL ${target.name} — ${target.url} (not responding)`);
    }
  }
  if (!allOk) {
    console.log('\nStart servers with: npm run dev');
    process.exit(1);
  }
})();
