// Turntable's browser extension: the part inside a music page.
//
// Does nothing until Turntable follows this tab. Then it reads the song from the page's
// media session (title, artist, album, cover) and its <audio>/<video> element (position,
// length, playing or not), and reports only when something changes: the player's own
// events say when, so nothing runs on a timer. It also marks the tab's title with ◉.

(() => {
  // Injected twice (by the manifest and by hand), once is enough; but a copy left over from
  // before the extension was reloaded is dead (its `chrome.runtime` is gone), so replace it.
  if (window.__turntable && window.__turntable()) return;
  const alive = () => { try { return !!chrome.runtime.id; } catch (e) { return false; } };
  window.__turntable = alive;

  const MARK = "◉ ";
  const top = window === window.top;
  let following = false;
  let lastSent = null;      // what was last reported, to send only changes
  let pending = null;       // a report waiting for a burst of events to settle
  let titleObserver = null;

  // ------------------------------------------------------------ reading the page

  const host = location.host;
  const service =
    /(^|\.)music\.youtube\.com$/.test(host) ? "youtubeMusic" :
    /(^|\.)open\.spotify\.com$/.test(host) ? "spotify" :
    /(^|\.)music\.apple\.com$/.test(host) ? "appleMusic" :
    /(^|\.)soundcloud\.com$/.test(host) ? "soundcloud" :
    /(^|\.)listen\.tidal\.com$/.test(host) ? "tidal" :
    /(^|\.)deezer\.com$/.test(host) ? "deezer" :
    /(^|\.)music\.amazon\./.test(host) ? "amazonMusic" :
    /(^|\.)pandora\.com$/.test(host) ? "pandora" :
    /(^|\.)bandcamp\.com$/.test(host) ? "bandcamp" : null;

  /** The page's player: the media element that's playing, else the one with the most loaded. */
  function media() {
    const all = [...document.querySelectorAll("video, audio")];
    return all.find(e => !e.paused && e.readyState > 0) || all.find(e => e.duration > 0) || all[0] || null;
  }

  function finite(x) { return typeof x === "number" && isFinite(x) ? x : null; }

  /** Per-site fixes where the generic reading isn't enough. Each returns changes to `s`. */
  const adapters = {
    youtubeMusic(s) {
      const v = new URLSearchParams(location.search).get("v");
      if (v) s.trackKey = "ytm:" + v;
      // An ad plays in the same <video>; the player bar says so.
      const bar = document.querySelector("ytmusic-player-bar");
      if (document.querySelector(".ytmusic-player-bar .advertisement, ytmusic-player-bar[is-ad]")
          || (bar && bar.querySelector(".ad-badge, .ytp-ad-simple-ad-badge"))
          || document.querySelector("#movie_player.ad-showing")) s.isAd = true;
    },
    spotify(s) {
      // The web player may play through Media Source without a reachable element: read the bar.
      if (s.position == null || s.duration == null) {
        const pos = parseClock(document.querySelector('[data-testid="playback-position"]')?.textContent);
        const dur = parseClock(document.querySelector('[data-testid="playback-duration"]')?.textContent);
        if (pos != null) s.position = pos;
        if (dur != null) s.duration = dur;
        const button = document.querySelector('[data-testid="control-button-playpause"]');
        if (button) s.playing = /pause/i.test(button.getAttribute("aria-label") || "");
      }
      const link = document.querySelector('[data-testid="context-item-link"]');
      if (link && link.href) s.trackKey = "spotify:" + link.href.split("/").pop().split("?")[0];
      if (document.querySelector('[data-testid="context-item-info-ad-subtitle"]')) s.isAd = true;
    },
  };

  function parseClock(text) {
    if (!text) return null;
    const parts = text.trim().replace(/^-/, "").split(":").map(Number);
    if (parts.some(isNaN)) return null;
    return parts.reduce((t, x) => t * 60 + x, 0);
  }

  function read() {
    const m = navigator.mediaSession && navigator.mediaSession.metadata;
    const el = media();
    const art = m && m.artwork && m.artwork.length
      ? [...m.artwork].sort((a, b) => size(b.sizes) - size(a.sizes))[0].src : null;
    const s = {
      type: "state",
      service,
      title: (m && m.title) || (top ? document.title.replace(MARK, "") : ""),
      artist: (m && m.artist) || "",
      album: (m && m.album) || "",
      artworkURL: art ? new URL(art, location.href).href : null,
      position: el ? finite(el.currentTime) : null,
      duration: el ? finite(el.duration) : null,
      playbackRate: el ? el.playbackRate : 1,
      playing: el ? !el.paused && !el.ended : (navigator.mediaSession && navigator.mediaSession.playbackState === "playing"),
      buffering: el ? !el.paused && el.readyState < 3 : false,
      isAd: false,
      trackKey: "",
    };
    if (service && adapters[service]) adapters[service](s);
    s.reportedAt = Date.now();
    return s;
  }

  function size(sizes) {
    const m = /(\d+)x(\d+)/.exec(sizes || "");
    return m ? Number(m[1]) * Number(m[2]) : 0;
  }

  // ------------------------------------------------------------ reporting

  /** True if `s` says something `lastSent` didn't: a different song, play/pause, speed,
   *  or a position that isn't where the last report would have it by now (a seek). */
  function changed(s) {
    const a = lastSent;
    if (!a) return true;
    for (const k of ["title", "artist", "album", "artworkURL", "playing", "buffering", "playbackRate", "isAd", "trackKey"])
      if (a[k] !== s[k]) return true;
    if ((a.duration == null) !== (s.duration == null) || Math.abs((a.duration || 0) - (s.duration || 0)) > 0.5) return true;
    if (s.position == null || a.position == null) return (s.position == null) !== (a.position == null);
    const expected = a.position + (a.playing && !a.buffering ? (s.reportedAt - a.reportedAt) / 1000 * a.playbackRate : 0);
    return Math.abs(s.position - expected) > 1;
  }

  /** Reports once a burst of events has settled (dragging the seek bar sends dozens). */
  function check() {
    if (!alive()) return stop();   // the extension was reloaded or removed
    if (!following || pending) return;
    pending = setTimeout(() => {
      pending = null;
      if (!following) return;
      // A frame without a player has nothing to add (embedded players live in frames).
      if (!top && !media()) return;
      const s = read();
      if (!s.title) return;
      if (!changed(s)) return;
      lastSent = s;
      chrome.runtime.sendMessage(s).catch(() => {});
    }, 150);
  }

  const events = ["play", "pause", "playing", "seeked", "loadedmetadata", "durationchange", "ratechange",
                  "waiting", "stalled", "ended", "emptied"];
  for (const ev of events) document.addEventListener(ev, check, true);

  // ------------------------------------------------------------ the mark

  function mark() {
    if (!alive()) return stop();
    if (top && following && !document.title.startsWith(MARK)) document.title = MARK + document.title.split(MARK).join("");
  }

  function unmark() {
    if (top && document.title.startsWith(MARK)) document.title = document.title.split(MARK).join("");
  }

  function start() {
    if (following) { lastSent = null; return check(); }
    following = true;
    lastSent = null;
    if (top) {
      mark();
      // The site rewrites the title as songs change: put the mark back, and look for a new
      // song (some players change the media session without any media event).
      titleObserver = new MutationObserver(() => { mark(); check(); });
      titleObserver.observe(document.head || document.documentElement, { subtree: true, childList: true, characterData: true });
    }
    check();
  }

  function stop() {
    following = false;
    if (titleObserver) { titleObserver.disconnect(); titleObserver = null; }
    clearTimeout(pending);
    pending = null;
    unmark();
  }

  chrome.runtime.onMessage.addListener((msg, sender, reply) => {
    if (msg.type === "follow") start();
    else if (msg.type === "unfollow") stop();
    reply(true);
  });

  // A page loaded in a followed tab (a reload) picks up again by itself.
  chrome.runtime.sendMessage({ type: "followed?" }).then(yes => { if (yes) start(); }).catch(() => {});
  // If the extension goes away (reloaded or removed), take the mark off.
  window.addEventListener("pagehide", unmark);
})();
