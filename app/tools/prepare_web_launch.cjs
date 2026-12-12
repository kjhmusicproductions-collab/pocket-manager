const { createHash } = require('node:crypto');
const { copyFileSync, readFileSync, writeFileSync } = require('node:fs');
const { extname, join } = require('node:path');

// GitHub Pages has a fixed CDN cache policy. Keep the app identity stable
// while giving changed code, manifest data and artwork fresh cache keys.
function prepareWebLaunch(directory) {
  const read = (name) => readFileSync(join(directory, name));
  const write = (name, data) => writeFileSync(join(directory, name), data);
  const digest = (data) => createHash('sha256').update(data).digest('hex').slice(0, 16);
  const versioned = (name) => `${name}?v=${digest(read(name))}`;
  const iconPath = (name) => {
    const extension = extname(name);
    const path = `${name.slice(0, -extension.length)}-${digest(read(name))}${extension}`;
    copyFileSync(join(directory, name), join(directory, path));
    return path;
  };

  const flutterBootstrap = 'flutter_bootstrap.js';
  const entrypoint = /"mainJsPath"\s*:\s*"main\.dart\.js"/;
  const generated = read(flutterBootstrap).toString();
  if (!entrypoint.test(generated)) throw new Error('Missing Flutter JS entry point');
  write(flutterBootstrap, generated.replace(entrypoint, `"mainJsPath":"${versioned('main.dart.js')}"`));

  const sourceIndex = read('index.html').toString();
  const manifest = JSON.parse(read('manifest.json'));
  if (manifest.id == null) {
    // Web Install needs an explicit ID. Match Chrome's previously inferred ID
    // (start_url) so existing installations keep the same identity.
    const base = sourceIndex.match(/<base href="([^"]+)">/)?.[1];
    if (!base?.startsWith('/')) throw new Error('Missing Flutter web base path');
    const startUrl = new URL(manifest.start_url, new URL(base, 'https://build.invalid'));
    manifest.id = startUrl.pathname + startUrl.search;
  }
  manifest.icons.forEach((icon) => { icon.src = iconPath(icon.src); });
  write('manifest.json', JSON.stringify(manifest, null, 2) + '\n');

  const index = sourceIndex
    .replace('href="manifest.json"', `href="${versioned('manifest.json')}"`)
    .replace('src="app-launch.js"', `src="${versioned('app-launch.js')}"`)
    .replace('data-bootstrap="flutter_bootstrap.js"', `data-bootstrap="${versioned(flutterBootstrap)}"`)
    .replace(/href="(favicon(?:-light)?\.png)"/g, (_, icon) => `href="${iconPath(icon)}"`)
    .replace('href="icons/apple-touch-icon.png"', `href="${iconPath('icons/apple-touch-icon.png')}"`);
  const revision = digest(index + '\n' + JSON.stringify(manifest));
  write('index.html', index.replace(
    'name="pocket-manager-launch-revision" content=""',
    `name="pocket-manager-launch-revision" content="${revision}"`,
  ));
}

if (require.main === module) prepareWebLaunch(process.argv[2]);
module.exports = { prepareWebLaunch };
