// Turntable's browser extension: the background half.
//
// Keeps a WebSocket open to Turntable on this Mac (127.0.0.1 only), lists tabs when
// Turntable asks (only while its Settings window is open), and follows the one tab
// Turntable picks: the content script in that tab reports what it plays, and this passes
// it on. Nothing here polls: besides the followed tab's own changes, the only traffic is a
// small ping every 20 seconds, which also keeps Chrome from unloading this worker.

importScripts("config.js");   // TURNTABLE = { port, token, build }, written by Turntable

const BROWSER = typeof safari !== "undefined" || /Safari/.test(navigator.userAgent) && !/Chrome/.test(navigator.userAgent)
  ? "safari" : "chrome";
const PING_EVERY = 20000;
const MARK = "◉ ";

let ws = null;
let pinger = null;
let retry = null;
// The followed tab ({tabId, host}), or a service to follow when one of its tabs plays
// ({service, hosts}). Kept in session storage: it outlives this worker being unloaded,
// and is forgotten when the browser quits (tab IDs don't survive that anyway).
let follow = null;
const ready = chrome.storage.session.get("follow").then(r => { follow = r.follow || null; });

function send(msg) {
  if (ws && ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify({ v: 1, ...msg }));
}

function connect() {
  if (ws && ws.readyState <= WebSocket.OPEN) return;
  clearTimeout(retry);
  let socket;
  try { socket = new WebSocket(`ws://127.0.0.1:${TURNTABLE.port}`); } catch (e) { return; }
  ws = socket;
  socket.onopen = async () => {
    await ready;
    send({ type: "hello", browser: BROWSER, version: chrome.runtime.getManifest().version,
           build: TURNTABLE.build, token: TURNTABLE.token });
    clearInterval(pinger);
    pinger = setInterval(() => send({ type: "ping" }), PING_EVERY);
    if (follow && follow.tabId != null) startFollowing(follow.tabId);   // pick up where we were
  };
  socket.onmessage = (ev) => { try { handle(JSON.parse(ev.data)); } catch (e) {} };
  socket.onclose = () => {
    clearInterval(pinger);
    if (ws === socket) ws = null;
    retry = setTimeout(connect, 5000);   // Turntable quit or restarted; the alarm also tries
  };
  socket.onerror = () => {};
}

async function setFollow(f) {
  showMark(follow && follow.tabId, f && f.tabId);
  follow = f;
  await chrome.storage.session.set({ follow: f });
}

async function handle(msg) {
  switch (msg.type) {
    case "listTabs": return listTabs();
    case "follow":
      if (msg.tabId != null) return followTab(msg.tabId);
      if (msg.service) return followService(msg.service, msg.hosts || []);
      return;
    case "unfollow": return unfollow();
    case "ping": return send({ type: "pong" });
    case "reload": return chrome.runtime.reload();   // Turntable updated this folder
  }
}

// ---------------------------------------------------------------- tabs

async function listTabs() {
  const [tabs, windows, front] = await Promise.all([
    chrome.tabs.query({}),
    chrome.windows.getAll({ windowTypes: ["normal"] }),
    chrome.windows.getLastFocused({ windowTypes: ["normal"] }).catch(() => null),
  ]);
  // Front window first, then the rest in the order the browser keeps them.
  const order = windows.map(w => w.id).sort((a, b) => (b === front?.id) - (a === front?.id));
  send({
    type: "tabs",
    tabs: tabs.filter(t => order.includes(t.windowId) && /^https?:/.test(t.url || "")).map(t => ({
      browser: BROWSER, tabId: t.id, windowId: t.windowId, windowIndex: order.indexOf(t.windowId) + 1,
      title: t.title || "", url: t.url || "", playing: !!t.audible, active: !!t.active && t.windowId === front?.id,
    })),
  });
}

function hostOf(url) { try { return new URL(url).host; } catch (e) { return ""; } }

async function followTab(tabId) {
  const old = follow;
  if (old && old.tabId != null && old.tabId !== tabId) tell(old.tabId, { type: "unfollow" });
  let tab;
  try { tab = await chrome.tabs.get(tabId); } catch (e) { await setFollow(null); return send({ type: "closed", tabId, why: "no such tab" }); }
  await setFollow({ tabId, host: hostOf(tab.url) });
  await startFollowing(tabId);
}

async function followService(service, hosts) {
  const old = follow;
  if (old && old.tabId != null) tell(old.tabId, { type: "unfollow" });
  await setFollow({ service, hosts });
  // A tab of it may be playing already.
  const tabs = await chrome.tabs.query({ audible: true });
  const t = tabs.find(t => matchesHosts(t.url, hosts));
  if (t) followTab(t.id);
}

function matchesHosts(url, hosts) {
  const h = hostOf(url);
  return hosts.some(x => h === x || h.endsWith("." + x));
}

async function unfollow() {
  if (follow && follow.tabId != null) tell(follow.tabId, { type: "unfollow" });
  await setFollow(null);
  chrome.action.setBadgeText({ text: "" });
}

/** Tells the content script in `tabId` to report, injecting it first if the page predates
 *  this extension (or isn't a known service and access was just granted). */
async function startFollowing(tabId) {
  if (await tell(tabId, { type: "follow" })) return showMark(null, tabId);
  try {
    await chrome.scripting.executeScript({ target: { tabId, allFrames: true }, files: ["content.js"] });
    await tell(tabId, { type: "follow" });
    showMark(null, tabId);
  } catch (e) {
    // No access to this site yet: the user grants it by clicking the toolbar button there.
    chrome.action.setBadgeBackgroundColor({ tabId, color: "#b5651d" });
    chrome.action.setBadgeText({ tabId, text: "!" });
    chrome.action.setTitle({ tabId, title: "Turntable: click to let it read this tab" }).catch(() => {});
    send({ type: "needsAccess", tabId });
  }
}

/** Sends to a tab's content script; false if none is listening. */
async function tell(tabId, msg) {
  try { await chrome.tabs.sendMessage(tabId, msg); return true; } catch (e) { return false; }
}

// The toolbar button: follow this tab. On a site that isn't a known music service, the
// same click asks for access to it (Chrome only asks during a click), once per site.
chrome.action.onClicked.addListener(async (tab) => {
  if (!/^https?:/.test(tab.url || "")) return;
  const origin = new URL(tab.url).origin + "/*";
  let allowed = false;
  try { allowed = await chrome.permissions.request({ origins: [origin] }); } catch (e) {}
  if (!allowed) return;
  if (!ws || ws.readyState !== WebSocket.OPEN) {
    chrome.action.setBadgeBackgroundColor({ tabId: tab.id, color: "#777777" });
    chrome.action.setBadgeText({ tabId: tab.id, text: "off" });
    chrome.action.setTitle({ tabId: tab.id, title: "Turntable isn't running" });
    connect();
    return;
  }
  // Turntable decides, and answers with "follow".
  send({ type: "pick", tab: { browser: BROWSER, tabId: tab.id, windowId: tab.windowId, windowIndex: 1,
                              title: tab.title || "", url: tab.url || "", playing: !!tab.audible, active: true } });
});

/** The button on the followed tab shows the record mark; everywhere else, nothing. */
function showMark(old, now) {
  if (old != null && old !== now) {
    chrome.action.setBadgeText({ tabId: old, text: "" }).catch(() => {});
    chrome.action.setTitle({ tabId: old, title: "Turntable: follow this tab" }).catch(() => {});
  }
  if (now != null) {
    chrome.action.setBadgeBackgroundColor({ tabId: now, color: "#8a5a2b" }).catch(() => {});
    chrome.action.setBadgeText({ tabId: now, text: "\u25C9" }).catch(() => {});
    chrome.action.setTitle({ tabId: now, title: "Turntable is following this tab" }).catch(() => {});
  }
}

// ---------------------------------------------------------------- the followed tab

chrome.runtime.onMessage.addListener((msg, sender, reply) => {
  const tabId = sender.tab && sender.tab.id;
  if (msg.type === "followed?") {   // a content script starting up asks whether its tab is followed
    ready.then(() => reply(!!follow && follow.tabId === tabId));
    return true;
  }
  if (msg.type === "state" && follow && follow.tabId === tabId) send({ ...msg, tabId });
});

chrome.tabs.onRemoved.addListener((tabId) => {
  if (follow && follow.tabId === tabId) { setFollow(null); send({ type: "closed", tabId, why: "tab closed" }); }
});

chrome.tabs.onUpdated.addListener((tabId, change, tab) => {
  if (!follow) return;
  // The followed tab went to another site: that's the music gone.
  if (follow.tabId === tabId && change.url && hostOf(change.url) !== follow.host) {
    tell(tabId, { type: "unfollow" });
    setFollow(null);
    send({ type: "closed", tabId, why: "went to " + hostOf(change.url) });
  }
  // Reconnecting: the first tab of the service that starts playing.
  if (follow.service && change.audible === true && matchesHosts(tab.url, follow.hosts)) followTab(tabId);
});

// Turntable may not be running when the browser starts, or may restart: try now and then.
chrome.alarms.create("connect", { periodInMinutes: 0.5 });
chrome.alarms.onAlarm.addListener(connect);
chrome.runtime.onStartup.addListener(connect);
chrome.runtime.onInstalled.addListener(connect);
connect();
