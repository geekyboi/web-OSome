/* TV Home: extra apps and buttons offered in Settings > Add apps > Home Assistant.

   Copy this file to Home Assistant's www folder:  /config/www/tvhome-apps.js
   (create the www folder if it doesn't exist, then restart Home Assistant once so it
   starts serving /local/). The TV loads it from
   http://<your-home-assistant>:8123/local/tvhome-apps.js each time you open that tab.

   Tiles added from this list stay linked to it: edit, remove or reorder entries here and
   the TV follows (at start-up, each time you come back to TV Home, and every 5 minutes).

   Each entry is a tile, in the same format as js/config.js:
     id       a fixed id, so you can rename the entry without the TV losing track (optional;
              without one its name is used)
     section  put it in this section by itself, e.g. "Gaming" (optional; without it, the
              entry is only offered in Settings, for you to add where you like)
     name     the label
     app      a TV app or input to launch, e.g. "com.webos.app.hdmi2"
     webhook  a Home Assistant webhook id to call
     url      a full address to POST to first, e.g. an ESPHome switch (use its IP address)
     actions  several steps in order: [{ webhook: "..." }, { app: "..." }]
     color    fill when selected (6-digit hex), optional
     symbol   a built-in icon: play, tv, film, note, power, house, speaker, input (optional)
     glyph    short text instead of an icon, e.g. "PS" (optional)

   Keep the "window.TVHOME_APPS =" line: loading the list as a script is what lets
   the TV read it without any CORS settings in Home Assistant.
*/
window.TVHOME_APPS = [
  { name: "Lights dim",   symbol: "film",  webhook: "lights_dim" },
  { name: "Night mode",   symbol: "note",  webhook: "amp_night" },
  { id: "steamdeck", section: "Gaming", name: "Steam Deck", glyph: "SD", fs: 44, color: "#1a9fff",
    actions: [ { webhook: "tv_steamdeck_on" }, { app: "com.webos.app.hdmi3" } ] }
];
