const fs = require('node:fs/promises');
const path = require('node:path');
const sharp = require('sharp');

async function main() {
  const root = path.resolve(__dirname, '..');
  const source = await fs.readFile(path.join(root, 'assets/branding/portpilot.svg'));
  await sharp(source).resize(512, 512).png().toFile(path.join(root, 'assets/branding/portpilot.png'));
  const sizes = [16, 20, 24, 32, 40, 48, 64, 96, 128, 256];
  const images = await Promise.all(sizes.map(size => sharp(source).resize(size, size).png().toBuffer()));
  const directory = Buffer.alloc(6 + 16 * sizes.length);
  directory.writeUInt16LE(1, 2);
  directory.writeUInt16LE(sizes.length, 4);
  let offset = directory.length;
  for (const [index, size] of sizes.entries()) {
    const entry = 6 + index * 16;
    directory[entry] = size === 256 ? 0 : size;
    directory[entry + 1] = directory[entry];
    directory.writeUInt16LE(1, entry + 4);
    directory.writeUInt16LE(32, entry + 6);
    directory.writeUInt32LE(images[index].length, entry + 8);
    directory.writeUInt32LE(offset, entry + 12);
    offset += images[index].length;
  }
  await fs.writeFile(path.join(root, 'windows/runner/resources/app_icon.ico'), Buffer.concat([directory, ...images]));
  console.log(`Generated ${sizes.length} icon frames and the application PNG from portpilot.svg.`);
}

main().catch(error => { console.error(error); process.exitCode = 1; });
