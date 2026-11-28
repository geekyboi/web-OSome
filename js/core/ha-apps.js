/* The apps list kept in Home Assistant (home-assistant/tvhome-apps.js, served from
   /local/tvhome-apps.js). It's offered in Settings > Add apps > Home Assistant, and the
   tiles added from it stay linked to it: when the file changes, the TV follows it
   (edits, removals, order, and new entries that name a section), with no settings to
   change on the TV. */
'use strict';

var HA_TILE_FIELDS = ['name', 'app', 'params', 'webhook', 'url', 'method', 'data', 'actions', 'delay', 'noTvIcon',
  'color', 'glyph', 'fs', 'symbol', 'icon', 'colorIcon'];

// The key that links a tile to its entry in the list: its id, or else its name.
function haKey(t) { return String((t && (t.id != null ? t.id : t.name)) || ''); }

// One entry of the list as a tile (known fields only, linked by its key). null if it isn't usable.
function haCleanTile(t) {
  if (!t || typeof t !== 'object' || !t.name) { return null; }
  if (!(t.app || t.webhook || t.url || (t.actions && t.actions.length))) { return null; }
  var out = {};
  HA_TILE_FIELDS.forEach(function (f) { if (t[f] != null) { out[f] = t[f]; } });
  out.name = String(out.name);
  out.ha = haKey(t);
  return out;
}

// The address of the list file, from the Home Assistant address and the list's path.
function haListUrl() {
  var path = HA.appsList || '/local/tvhome-apps.js';
  if (/^https?:\/\//i.test(path)) { return path; }
  return String(HA.url || '').replace(/\/+$/, '') + (path.charAt(0) === '/' ? '' : '/') + path;
}

/* Load the list: cb(err, entries), entries as written in the file (not yet cleaned).
   A .js list is loaded as a script (window.TVHOME_APPS = [...]): a script tag isn't subject
   to CORS, so Home Assistant needs no extra settings. A .json URL is fetched instead, which
   does need CORS allowed in Home Assistant. The time added to the address stops the TV (or
   Home Assistant) handing back an old copy. */
function haFetchList(cb) {
  var url = haListUrl();
  if (!/^https?:\/\//i.test(url)) { cb('Set the Home Assistant address first.'); return; }
  var bust = (url.indexOf('?') < 0 ? '?' : '&') + 't=' + Date.now();
  // Check what the file gave us.
  function done(list) {
    if (list && !Array.isArray(list) && list.apps) { list = list.apps; }
    if (!Array.isArray(list)) { cb('The list at ' + url + ' isn’t an array of apps. Check it starts with window.TVHOME_APPS = ['); return; }
    cb(null, list);
  }
  if (/\.json(\?|$)/i.test(url)) {
    fetch(url + bust, { mode: 'cors', cache: 'no-store' })
      .then(function (r) { if (!r.ok) { throw new Error('HTTP ' + r.status); } return r.json(); })
      .then(done, function (e) { cb('Couldn’t read ' + url + ' (' + e.message + '). A .json list needs CORS; a .js list doesn’t.'); });
    return;
  }
  try { delete window.TVHOME_APPS; } catch (e) { window.TVHOME_APPS = undefined; }
  var s = document.createElement('script');
  var finished = false, mistake = null;
  var timer = setTimeout(function () { finish('Timed out loading ' + url); }, 6000);
  // A typing mistake in the file (e.g. "url::") stops it running: catch the browser's message.
  function onErr(ev) {
    if (ev && ev.filename && ev.filename.indexOf(url) === 0) {
      mistake = 'There’s a mistake in ' + url + ' on line ' + ev.lineno + ': ' + ev.message;
      if (ev.preventDefault) { ev.preventDefault(); }
    } else if (ev && !ev.filename && /script error/i.test(ev.message || '')) {
      // from another address (as on the TV) the browser hides the details
      mistake = 'There’s a typing mistake in ' + url + ' (look for a missing comma or bracket, or a doubled colon).';
    }
  }
  window.addEventListener('error', onErr);
  // Tidy up and report.
  function finish(err) {
    if (finished) { return; }
    finished = true;
    clearTimeout(timer);
    window.removeEventListener('error', onErr);
    if (s.parentNode) { s.parentNode.removeChild(s); }
    var list = window.TVHOME_APPS;
    try { delete window.TVHOME_APPS; } catch (e) { window.TVHOME_APPS = undefined; }
    if (err || (mistake && !Array.isArray(list))) { cb(err || mistake); return; }
    done(list);
  }
  s.onload = function () { finish(null); };
  s.onerror = function () { finish('Couldn’t load ' + url + '. Check the file is in Home Assistant’s www folder.'); };
  s.src = url + bust;
  document.head.appendChild(s);
}

// The section an entry asks for (matched by id or name, any case). -1 if there's none by that name.
function haSectionIndex(cats, want) {
  var w = String(want).toLowerCase();
  for (var i = 0; i < cats.length; i++) {
    if (String(cats[i].id || '').toLowerCase() === w || String(cats[i].label || '').toLowerCase() === w) { return i; }
  }
  return -1;
}

/* Bring the linked tiles in cats into line with the list (changes cats; returns it):
   - linked tiles take the entry's current name, icon and actions;
   - linked tiles whose entry has gone are removed;
   - linked tiles in a section keep their places among the other tiles, but in the list's order;
   - an entry with  section: "..."  is put in that section (made if needed) if it isn't there;
   - a tile added before linking existed is linked if its name matches an entry. */
function haApplyList(cats, list) {
  var byKey = {}, order = {}, present = {};
  list.forEach(function (raw, n) {
    var k = haKey(raw);
    if (!k) { return; }
    present[k] = true;            // an entry that's there but not usable (e.g. half written) doesn't remove its tile
    var t = haCleanTile(raw);
    if (t && !byKey[k]) { byKey[k] = { tile: t, section: raw.section, n: n }; order[k] = n; }
  });
  var byName = {};
  Object.keys(byKey).forEach(function (k) { byName[byKey[k].tile.name] = k; });
  var linked = {};
  cats.forEach(function (c) { (c.tiles || []).forEach(function (t) { if (t.ha) { linked[t.ha] = true; } }); });
  // link older tiles by name, update linked ones, drop ones whose entry has gone
  cats.forEach(function (c) {
    c.tiles = (c.tiles || []).filter(function (t) {
      if (!t.ha && byName[t.name] && !linked[byName[t.name]]) { t.ha = byName[t.name]; linked[t.ha] = true; }
      if (!t.ha) { return true; }
      if (!present[t.ha] && !isLocked(t)) { return false; }
      return true;
    }).map(function (t) {
      var e = t.ha && byKey[t.ha];
      return e ? JSON.parse(JSON.stringify(e.tile)) : t;
    });
  });
  // entries that name a section: make sure they're in it
  Object.keys(byKey).forEach(function (k) {
    var e = byKey[k];
    if (e.section == null || e.section === '') { return; }
    var si = haSectionIndex(cats, e.section);
    if (si < 0) {
      cats.push({ id: 'ha-' + String(e.section).toLowerCase().replace(/[^a-z0-9]+/g, '-'), label: String(e.section), tiles: [] });
      si = cats.length - 1;
    }
    var there = cats[si].tiles.some(function (t) { return t.ha === k; });
    if (there) { return; }
    // move it from another section if it's somewhere else, otherwise add it
    cats.forEach(function (c, ci) {
      if (ci !== si) { c.tiles = c.tiles.filter(function (t) { return t.ha !== k; }); }
    });
    cats[si].tiles.push(JSON.parse(JSON.stringify(e.tile)));
  });
  // the list's order, in the places the linked tiles already hold
  cats.forEach(function (c) {
    var at = [], mine = [];
    c.tiles.forEach(function (t, i) { if (t.ha && order[t.ha] != null) { at.push(i); mine.push(t); } });
    mine.sort(function (a, b) { return order[a.ha] - order[b.ha]; });
    at.forEach(function (i, j) { c.tiles[i] = mine[j]; });
  });
  // a section made only for the list that's now empty goes too
  return cats.filter(function (c) { return !(/^ha-/.test(c.id || '') && !c.tiles.length); });
}

var haSyncAt = 0, haSyncWaits = 0, haSyncBusy = false;
/* Read the list and bring the screen into line with it. Runs at start-up, when TV Home comes
   back to the front, and every few minutes while it's in front. minGap (ms): skip if it ran
   more recently than that. Nothing changes if the list can't be read. */
function syncHaApps(minGap) {
  if (!HA.url && !/^https?:\/\//i.test(HA.appsList || '')) { return; }
  if (haSyncBusy || Date.now() - haSyncAt < (minGap || 0)) { return; }
  // wait for the service's copy of the layout, so ours isn't replaced straight after
  if ((svc.state === 'checking' || (svc.following && !svc.ready)) && haSyncWaits < 10) {
    haSyncWaits++;
    setTimeout(function () { syncHaApps(minGap); }, 3000);
    return;
  }
  haSyncBusy = true;
  haSyncAt = Date.now();
  haFetchList(function (err, list) {
    haSyncBusy = false;
    if (err) { if (window.console) { console.warn('TV Home: Home Assistant apps list: ' + err); } return; }
    if (settingsOpen()) { haSyncAt = 0; setTimeout(function () { syncHaApps(0); }, 30000); return; }   // not under someone using Settings
    var before = JSON.stringify(CFG.categories || []);
    var after = haApplyList(JSON.parse(before), list);
    if (JSON.stringify(after) === before) { return; }
    saveLayout(after);
    rerender();
  });
}
