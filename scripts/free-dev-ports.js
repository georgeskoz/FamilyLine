/**
 * Frees ports 3000 and 3001 before starting dev servers.
 * Prevents EADDRINUSE and browser errors -101 / -102 (connection refused).
 */
const { execSync } = require('child_process');

const PORTS = [3000, 3001];

function killPortWin(port) {
  try {
    const output = execSync(
      `netstat -ano | findstr ":${port}" | findstr "LISTENING"`,
      { encoding: 'utf8', stdio: ['pipe', 'pipe', 'ignore'] }
    );
    const pids = new Set();
    for (const line of output.split('\n')) {
      const parts = line.trim().split(/\s+/);
      const pid = parts[parts.length - 1];
      if (pid && /^\d+$/.test(pid)) pids.add(pid);
    }
    for (const pid of pids) {
      try {
        execSync(`taskkill /F /PID ${pid}`, { stdio: 'ignore' });
        console.log(`Freed port ${port} (PID ${pid})`);
      } catch {
        // Process may already be gone
      }
    }
  } catch {
    // No listener on this port
  }
}

function killPortUnix(port) {
  try {
    execSync(`lsof -ti:${port} | xargs kill -9`, { stdio: 'ignore', shell: true });
    console.log(`Freed port ${port}`);
  } catch {
    // No listener on this port
  }
}

console.log('Checking dev ports 3000 and 3001...');
for (const port of PORTS) {
  if (process.platform === 'win32') {
    killPortWin(port);
  } else {
    killPortUnix(port);
  }
}
console.log('Ports ready.');
