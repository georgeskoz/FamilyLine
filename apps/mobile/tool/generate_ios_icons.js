const fs = require("fs");
const path = require("path");
const zlib = require("zlib");

const NAVY = [0x1e, 0x3a, 0x5f];
const CORAL = [0xe0, 0x7a, 0x5f];
const CREAM = [0xfa, 0xf8, 0xf5];

const SIZES = {
  "Icon-App-20x20@1x.png": 20,
  "Icon-App-20x20@2x.png": 40,
  "Icon-App-20x20@3x.png": 60,
  "Icon-App-29x29@1x.png": 29,
  "Icon-App-29x29@2x.png": 58,
  "Icon-App-29x29@3x.png": 87,
  "Icon-App-40x40@1x.png": 40,
  "Icon-App-40x40@2x.png": 80,
  "Icon-App-40x40@3x.png": 120,
  "Icon-App-60x60@2x.png": 120,
  "Icon-App-60x60@3x.png": 180,
  "Icon-App-76x76@1x.png": 76,
  "Icon-App-76x76@2x.png": 152,
  "Icon-App-83.5x83.5@2x.png": 167,
  "Icon-App-1024x1024@1x.png": 1024,
};

function crc32(buffer) {
  return zlib.crc32(buffer);
}

function chunk(tag, data) {
  const tagBuf = Buffer.from(tag);
  const length = Buffer.alloc(4);
  length.writeUInt32BE(data.length);
  const crcBuf = Buffer.alloc(4);
  crcBuf.writeUInt32BE(crc32(Buffer.concat([tagBuf, data])));
  return Buffer.concat([length, tagBuf, data, crcBuf]);
}

function writePng(filePath, pixels, size) {
  const raw = Buffer.alloc(size * (1 + size * 3));
  let offset = 0;
  for (let y = 0; y < size; y += 1) {
    raw[offset] = 0;
    offset += 1;
    for (let x = 0; x < size; x += 1) {
      const color = pixels[y][x];
      raw[offset] = color[0];
      raw[offset + 1] = color[1];
      raw[offset + 2] = color[2];
      offset += 3;
    }
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(size, 0);
  ihdr.writeUInt32BE(size, 4);
  ihdr[8] = 8;
  ihdr[9] = 2;
  const png = Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk("IHDR", ihdr),
    chunk("IDAT", zlib.deflateSync(raw, { level: 9 })),
    chunk("IEND", Buffer.alloc(0)),
  ]);
  fs.writeFileSync(filePath, png);
}

function lerp(a, b, t) {
  return Math.round(a + (b - a) * t);
}

function roundedRect(x, y, size, inset, radius) {
  const left = inset;
  const top = inset;
  const right = size - inset;
  const bottom = size - inset;
  if (x < left || x > right || y < top || y > bottom) return false;
  const cx = Math.min(Math.max(x, left + radius), right - radius);
  const cy = Math.min(Math.max(y, top + radius), bottom - radius);
  if (Math.abs(x - cx) <= radius && Math.abs(y - cy) <= radius) {
    return (x - cx) ** 2 + (y - cy) ** 2 <= radius ** 2;
  }
  return true;
}

function bar(x, y, size, x0, x1, y0, y1) {
  return x >= x0 * size && x <= x1 * size && y >= y0 * size && y <= y1 * size;
}

function makeIcon(size) {
  const pixels = [];
  const inset = size * 0.08;
  const radius = size * 0.18;
  for (let y = 0; y < size; y += 1) {
    const row = [];
    for (let x = 0; x < size; x += 1) {
      let color = NAVY;
      if (roundedRect(x + 0.5, y + 0.5, size, inset, radius)) {
        color = CORAL;
        if (
          bar(x + 0.5, y + 0.5, size, 0.34, 0.46, 0.28, 0.74) ||
          bar(x + 0.5, y + 0.5, size, 0.34, 0.68, 0.28, 0.38) ||
          bar(x + 0.5, y + 0.5, size, 0.34, 0.6, 0.46, 0.56)
        ) {
          color = CREAM;
        }
      } else {
        const t = Math.max(
          0,
          Math.min(1, Math.min(x, y, size - 1 - x, size - 1 - y) / Math.max(size * 0.12, 1)),
        );
        color = [lerp(14, NAVY[0], t), lerp(24, NAVY[1], t), lerp(40, NAVY[2], t)];
      }
      row.push(color);
    }
    pixels.push(row);
  }
  return pixels;
}

const outDir = path.join(__dirname, "..", "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset");
fs.mkdirSync(outDir, { recursive: true });
for (const [filename, size] of Object.entries(SIZES)) {
  writePng(path.join(outDir, filename), makeIcon(size), size);
  console.log(`wrote ${filename} (${size}x${size})`);
}
