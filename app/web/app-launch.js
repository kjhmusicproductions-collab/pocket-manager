(() => {
  const bootstrap = document.currentScript.dataset.bootstrap;
  const revisionMeta = 'meta[name="pocket-manager-launch-revision"]';
  const base = new URL(document.baseURI);
  const ua = navigator.userAgent;
  const appleMobile = /iPhone|iPad|iPod/.test(ua) ||
    (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1);
  const chrome = /CriOS\//.test(ua) ||
    (/Chrome\//.test(ua) && !/Edg|OPR\/|SamsungBrowser\//.test(ua));
  const safari = /Safari\//.test(ua) &&
    !/Chrome\/|Chromium\/|CriOS\/|FxiOS\/|Edg|OPR\/|SamsungBrowser\//.test(ua);
  let prompt;
  let installed = false;
  let installing = false;

  window.addEventListener('beforeinstallprompt', (event) => {
    if (chrome && !appleMobile) {
      event.preventDefault();
      prompt = event;
    }
  });
  window.addEventListener('appinstalled', () => {
    installed = true;
    prompt = undefined;
  });

  window.pocketManagerLaunch = {
    action() {
      if (installed || navigator.standalone ||
          window.matchMedia('(display-mode: standalone), (display-mode: fullscreen)').matches) return '';
      if (safari) return appleMobile ? 'iosChrome' : 'chrome';
      if (chrome) return appleMobile ? 'iosInstall' : 'install';
      return '';
    },
    url() {
      return base.href;
    },
    openChrome() {
      if (base.protocol !== 'https:' && base.protocol !== 'http:') return;
      if (appleMobile) {
        window.location.href = base.href.replace(/^https?:/, base.protocol === 'https:' ? 'googlechromes:' : 'googlechrome:');
      } else if (/Macintosh/.test(ua)) {
        window.location.href = 'google-chrome://' + base.href;
      }
    },
    async install() {
      if (installing) return 'pending';
      installing = true;
      try {
        // Chrome's Web Install API must run within the original button click.
        if (typeof navigator.install === 'function') {
          await navigator.install();
          installed = true;
          return 'accepted';
        }
        if (!prompt) return 'unavailable';
        const event = prompt;
        prompt = undefined;
        await event.prompt();
        const { outcome } = await event.userChoice;
        if (outcome === 'accepted') installed = true;
        return outcome;
      } catch (error) {
        return error?.name === 'AbortError' ? 'dismissed' : 'unavailable';
      } finally {
        installing = false;
      }
    },
  };

  async function launch() {
    const currentRevision = document.querySelector(revisionMeta)?.content;
    const page = new URL(window.location.href);
    const retry = 'pm-launch';
    if (page.searchParams.has(retry)) {
      // The fresh navigation already happened. Remove the internal marker
      // before Flutter starts so it cannot become an installed launch URL.
      page.searchParams.delete(retry);
      window.history.replaceState(window.history.state, '', page);
    } else if (currentRevision) {
      const freshPage = new URL(page);
      freshPage.searchParams.set(retry, Date.now().toString(36));
      const request = new AbortController();
      const timer = setTimeout(() => request.abort(), 2000);
      try {
        const response = await fetch(freshPage, { cache: 'no-store', signal: request.signal });
        if (response.ok) {
          const html = new DOMParser().parseFromString(await response.text(), 'text/html');
          const latest = html.querySelector(revisionMeta)?.content;
          if (latest && latest !== currentRevision) {
            window.location.replace(freshPage);
            return;
          }
        }
      } catch {
        // If the version check is unavailable, still try the current shell.
      } finally {
        clearTimeout(timer);
      }
    }

    const script = document.createElement('script');
    script.src = new URL(bootstrap, base).href;
    document.body.append(script);
  }

  void launch();
})();
