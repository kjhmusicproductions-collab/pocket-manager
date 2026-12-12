const assert = require('node:assert/strict');
const { cpSync, mkdtempSync, readFileSync, rmSync, writeFileSync } = require('node:fs');
const { tmpdir } = require('node:os');
const { join } = require('node:path');
const test = require('node:test');
const vm = require('node:vm');
const { prepareWebLaunch } = require('./prepare_web_launch.cjs');

const web = join(__dirname, '..', 'web');
const launchScript = readFileSync(join(web, 'app-launch.js'), 'utf8');
const base = 'https://example.test/pocket-manager-preview/';
const macSafari = 'Mozilla/5.0 (Macintosh) Version/26.0 Safari/605.1.15';
const macChrome = 'Mozilla/5.0 (Macintosh) Chrome/154.0 Safari/537.36';

async function launch({
  userAgent = macChrome, maxTouchPoints = 0, standalone = false,
  current = '', latest = '', query = '', offline = false,
  nativeInstall,
} = {}) {
  const calls = { scripts: [], fetch: [], navigations: [], history: [] };
  const events = new Map();
  let server = { latest, offline };
  const location = {
    href: `${base}${query}`,
    replace: (url) => calls.navigations.push(url.href),
  };
  const window = {
    location,
    addEventListener: (type, callback) => events.set(type, callback),
    history: { replaceState: (_, __, url) => calls.history.push(url.href) },
    matchMedia: () => ({ matches: standalone }),
  };
  const document = {
    baseURI: base,
    currentScript: { dataset: { bootstrap: 'flutter_bootstrap.js?v=build' } },
    querySelector: () => ({ content: current }),
    body: { append: ({ src }) => calls.scripts.push(src) },
    createElement: () => ({}),
  };
  class DOMParser {
    parseFromString() {
      return { querySelector: () => ({ content: server.latest }) };
    }
  }
  const fetch = async (url, { cache }) => {
    calls.fetch.push({ url: url.href, cache });
    if (server.offline) throw new Error('offline');
    return { ok: true, text: async () => '' };
  };
  vm.runInNewContext(launchScript, {
    window, document, navigator: { userAgent, maxTouchPoints, install: nativeInstall }, fetch,
    Date, URL, DOMParser, AbortController, setTimeout, clearTimeout,
  });
  await new Promise(setImmediate);
  return { calls, events, location, app: window.pocketManagerLaunch,
    setServer: (state) => { server = state; } };
}

test('updated shell replaces a stale initial URL before Flutter starts', async () => {
  const { calls } = await launch({ current: 'old-revision', latest: 'new-revision', query: '?build=13#editor' });
  const [requested] = calls.fetch;
  assert.equal(requested.cache, 'no-store');
  assert.equal(calls.navigations[0], requested.url);
  assert.equal(new URL(requested.url).searchParams.get('build'), '13');
  assert.equal(new URL(requested.url).hash, '#editor');
  assert.deepEqual(calls.scripts, []);
});

test('matching, offline, dev and retried launches each start Flutter once', async () => {
  const bootstrap = base + 'flutter_bootstrap.js?v=build';
  for (const input of [
    { current: 'same', latest: 'same' }, { current: 'same', offline: true }, {},
    { current: 'old-revision', latest: 'new-revision', query: '?keep=1&pm-launch=attempt#preset' },
  ]) {
    const { calls } = await launch(input);
    assert.deepEqual(calls.scripts, [bootstrap]);
    assert.deepEqual(calls.navigations, []);
    if (input.query) {
      assert.deepEqual(calls.history, [base + '?keep=1#preset']);
      assert.deepEqual(calls.fetch, []);
    }
  }
});

test('Settings retries errors and reports updates without leaving an open editor', async () => {
  const { app, calls, setServer } = await launch({
    current: 'loaded', latest: 'loaded', query: '?keep=1#editor',
  });
  assert.equal(await app.checkForUpdate(), 'current');
  setServer({ offline: true });
  assert.equal(await app.checkForUpdate(), 'unavailable');
  setServer({ latest: '' });
  assert.equal(await app.checkForUpdate(), 'unavailable');
  setServer({ latest: 'published' });
  assert.equal(await app.checkForUpdate(), 'available');
  assert.deepEqual(calls.navigations, []);
  assert.equal(calls.scripts.length, 1);
  app.reloadForUpdate();
  const next = new URL(calls.navigations[0]);
  assert(next.searchParams.has('pm-launch'));
  assert.equal(next.searchParams.get('keep'), '1');
  assert.equal(next.hash, '#editor');
});

test('Safari chooses the Chrome handoff for macOS and desktop-style iPad', async () => {
  const mac = await launch({ userAgent: macSafari });
  assert.equal(mac.app.action(), 'chrome');
  mac.app.openChrome();
  assert.equal(mac.location.href, 'google-chrome://' + base);
  const ipad = await launch({ userAgent: macSafari, maxTouchPoints: 5 });
  assert.equal(ipad.app.action(), 'iosChrome');
  ipad.app.openChrome();
  assert.equal(ipad.location.href, 'googlechromes://example.test/pocket-manager-preview/');
  assert.equal(ipad.app.url(), base);
  const edge = await launch({ userAgent: macChrome + ' Edg/154.0' });
  assert.equal(edge.app.action(), '');
});

test('Chrome install is opt-in, handles cancel or unavailable, and hides when installed', async () => {
  const { app, events } = await launch();
  assert.equal(app.action(), 'install');
  assert.equal(await app.install(), 'unavailable');
  let asked = 0;
  let prevented = 0;
  const capture = (outcome) => events.get('beforeinstallprompt')({
    preventDefault() { prevented++; },
    prompt() { asked++; },
    userChoice: Promise.resolve({ outcome }),
  });
  capture('dismissed');
  assert.equal(asked, 0);
  assert.equal(await app.install(), 'dismissed');
  assert.equal(app.action(), 'install');
  capture('accepted');
  assert.equal(await app.install(), 'accepted');
  assert.equal(asked, 2);
  assert.equal(prevented, 2);
  assert.equal(app.action(), '');
  assert.equal((await launch({ standalone: true })).app.action(), '');
  const ios = await launch({ userAgent: 'Mozilla/5.0 (iPhone) CriOS/154 Mobile Safari/604.1' });
  assert.equal(ios.app.action(), 'iosInstall');
});

test('Chrome uses Web Install on the first click without a legacy event', async () => {
  let complete;
  let requests = 0;
  const { app } = await launch({
    nativeInstall: () => {
      requests++;
      return new Promise((resolve) => { complete = resolve; });
    },
  });
  assert.equal(requests, 0);
  const installation = app.install();
  assert.equal(requests, 1);
  assert.equal(await app.install(), 'pending');
  complete();
  assert.equal(await installation, 'accepted');
  assert.equal(app.action(), '');
});

test('native cancel keeps installation available without opening another prompt', async () => {
  let requests = 0;
  let legacyRequests = 0;
  const { app, events } = await launch({
    nativeInstall: async () => {
      requests++;
      if (requests === 1) throw { name: 'AbortError' };
    },
  });
  events.get('beforeinstallprompt')({
    preventDefault() {},
    prompt() { legacyRequests++; },
  });
  assert.equal(await app.install(), 'dismissed');
  assert.equal(app.action(), 'install');
  assert.equal(legacyRequests, 0);
  assert.equal(await app.install(), 'accepted');
});

test('a native setup error falls back to installation options and permits retry', async () => {
  const { app } = await launch({
    nativeInstall: async () => { throw { name: 'DataError' }; },
  });
  assert.equal(await app.install(), 'unavailable');
  assert.equal(app.action(), 'install');
  assert.equal(await app.install(), 'unavailable');
});

test('build fingerprints executable inputs and all install icons without changing the app identity', (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'pm-launch-test-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const manifestSource = JSON.parse(readFileSync(join(web, 'manifest.json')));
  const build = (code, base = '/pocket-manager/') => {
    cpSync(web, directory, { recursive: true, filter: (path) => !path.includes('dsp_level_worker') });
    const index = readFileSync(join(web, 'index.html'), 'utf8');
    writeFileSync(join(directory, 'index.html'), index.replace('$FLUTTER_BASE_HREF', base));
    writeFileSync(join(directory, 'main.dart.js'), code);
    writeFileSync(join(directory, 'flutter_bootstrap.js'), '{"mainJsPath":"main.dart.js"}');
    prepareWebLaunch(directory);
    return {
      index: readFileSync(join(directory, 'index.html'), 'utf8'),
      bootstrap: readFileSync(join(directory, 'flutter_bootstrap.js'), 'utf8'),
      manifest: JSON.parse(readFileSync(join(directory, 'manifest.json'))),
    };
  };
  const a = build('old code');
  const b = build('new code');
  assert.notEqual(a.index.match(/launch-revision" content="(\w+)"/)[1],
    b.index.match(/launch-revision" content="(\w+)"/)[1]);
  assert.notEqual(a.bootstrap, b.bootstrap);
  assert.match(b.index, /href="manifest\.json\?v=[a-f0-9]{16}"/);
  assert.equal(b.manifest.start_url, manifestSource.start_url);
  assert.equal(b.manifest.scope, manifestSource.scope);
  assert.equal(b.manifest.id, '/pocket-manager/');
  assert.equal(build('preview code', '/pocket-manager-preview/').manifest.id, '/pocket-manager-preview/');
  assert.equal(build('root code', '/').manifest.id, '/');
  for (const [i, icon] of b.manifest.icons.entries()) {
    const original = manifestSource.icons[i].src;
    assert.notEqual(icon.src, original);
    assert.deepEqual(readFileSync(join(directory, icon.src)), readFileSync(join(web, original)));
  }
  assert.match(b.index, /apple-touch-icon-\w+\.png/);
  assert.match(b.index, /favicon-\w+\.png/);
  const lightFavicon = b.index.match(/href="(favicon-light-[a-f0-9]{16}\.png)" media="\(prefers-color-scheme: light\)"/)[1];
  assert.deepEqual(readFileSync(join(directory, lightFavicon)), readFileSync(join(web, 'favicon-light.png')));
});
