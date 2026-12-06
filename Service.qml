import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Hyprland 0.55+ dropped `hyprctl keyword` for opacity. Per-window opacity is
// a dynamic window prop, set with hl.dsp.window.set_prop. The rule string
// "0.8 override" does not expand through set_prop; the split props do:
// opacity, opacity_override, opacity_inactive, opacity_inactive_override,
// and opacity_fullscreen(_override), which Hyprland uses instead of the other
// two while a window is fullscreen.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string omarchyPath: ""

  property bool hasWindow: false
  property string windowTitle: ""
  property string classText: ""
  property string focusedAddress: ""
  property string pinnedAddress: ""
  property bool adjusting: false
  property int level: 100
  property bool opaque: false
  property bool borderless: false
  // Global borderless zeroes Hyprland's own border_size, so it covers every
  // workspace and windows opened later. A config reload (theme change) puts
  // the theme's width back, so it is re-applied on configreloaded.
  property bool globalBorderless: false
  property string lastError: ""

  property int generation: 0
  property bool readAgain: false
  property int pendingLevel: -1
  // Pending Hyprland writes. Bounded: past maxQueue the oldest is dropped,
  // and everything waiting is sent as one `hyprctl eval` when the previous one
  // finishes, so a slow compositor sees one batch instead of a backlog. Each
  // entry is a self-contained `do ... end` block of idempotent set_prop calls,
  // so running them in order in one script gives the same result.
  property var writeQueue: []
  readonly property int maxQueue: 32
  property bool writing: false

  // Video windows are never made transparent. The guard pins them solid and
  // remembers the level this plugin last gave each window, so a browser that
  // leaves YouTube goes back to what it had.
  property var videoAddresses: ({})
  // The guard state is saved so a shell restart can still release windows an
  // earlier run locked.
  property bool guardLoaded: false
  property string lastSaved: ""
  // The guard file is ~/.local/state/omafade/guard.json, but this file never
  // opens it by pathname: bin/omafade-state walks HOME -> .local -> state ->
  // omafade descriptor by descriptor with O_NOFOLLOW and owner/type checks,
  // bounds the read, and replaces the file through an O_EXCL temporary renamed
  // via the verified directory. It runs as /usr/bin/python3 -I with an
  // environment of exactly {HOME}. If it refuses the hierarchy once, nothing is
  // written for the rest of the session.
  readonly property string home: Quickshell.env("HOME") || ""
  readonly property bool homeOk: home.charAt(0) === "/" && home.indexOf("..") === -1
  readonly property string stateHelper: {
    var u = Qt.resolvedUrl("bin/omafade-state").toString()
    return u.indexOf("file://") === 0 ? decodeURIComponent(u.substring(7)) : ""
  }
  readonly property var stateCommand: ["/usr/bin/python3", "-I", "-S", "-B", "--", stateHelper]
  readonly property int stateLimit: 64 * 1024
  property bool stateWritable: true
  property bool stateDirty: false
  property var levels: ({})
  // "All windows" also sets this: a window that opens afterwards starts at
  // this level (0 = off). Windows open when OmaFade starts are left alone,
  // and video windows stay solid as always.
  property int defaultLevel: 0
  property var knownAddresses: ({})
  property bool knownSeeded: false
  property bool targetIsVideo: false
  readonly property var videoClassPattern: /^(mpv|vlc|org\.videolan\.vlc|celluloid|io\.github\.celluloid_player\.celluloid|haruna|org\.kde\.haruna|totem|org\.gnome\.totem|org\.gnome\.showtime|smplayer|mplayer|kodi|stremio|freetube|jellyfinmediaplayer|com\.github\.iwalton3\.jellyfin-media-player|plexmediaplayer|mpc-qt|io\.github\.mpc_qt\.mpc-qt|org\.kde\.dragonplayer|discord|vesktop|webcord|legcord|equibop)$/i
  readonly property var videoSitePattern: /(youtube|netflix|twitch|primevideo|disneyplus|hulu|vimeo|crunchyroll|plex|jellyfin|tubi|peacocktv|paramountplus|discord|twitter)\.|(^|[-.])x\.com__/i
  readonly property var videoTitlePattern: /\b(YouTube|Discord)\b| \/ X( - |$)|^X( - |$)| - (Netflix|Twitch|Prime Video|Disney\+|Hulu|Vimeo|Crunchyroll|Plex|Jellyfin)( - |$)|^(Netflix|Twitch|Prime Video|Disney\+|Hulu|Plex|Jellyfin)( - |$)/
  // Chromium, Brave, Edge, Vivaldi and Firefox PWAs get their own classes.
  readonly property var pwaClassPattern: /^(chrome|chromium|brave|msedge|vivaldi|opera|thorium|helium)-|^FFPWA-/i
  readonly property var pipPattern: /^picture.in.picture$/i

  function hexAddress(raw) {
    var text = String(raw || "").trim().replace(/^address:/i, "")
    if (/^0x[0-9a-fA-F]+$/.test(text)) return text
    if (/^[0-9a-fA-F]+$/.test(text)) return "0x" + text
    return ""
  }

  function addressOf(toplevel) {
    if (!toplevel) return ""
    var direct = hexAddress(toplevel.address)
    if (direct) return direct
    var ipc = toplevel.lastIpcObject
    if (!ipc) return ""
    return hexAddress(ipc.address || ipc["address"] || "")
  }

  function quote(value) {
    return "\"" + String(value).replace(/\\/g, "\\\\").replace(/"/g, "\\\"") + "\""
  }

  function clamp(value, floor) {
    var n = Math.round(Number(value))
    var min = Math.round(Number(floor))
    if (!isFinite(n)) n = 100
    if (!isFinite(min)) min = 15
    min = Math.max(5, Math.min(80, min))
    return Math.max(min, Math.min(100, n))
  }

  function configuredInt(key, fallback, min, max) {
    var entry = layoutEntry()
    var raw = entry && entry[key] !== undefined && entry[key] !== null ? entry[key] : fallback
    var n = Math.round(Number(raw))
    if (!isFinite(n)) n = fallback
    return Math.max(min, Math.min(max, n))
  }

  function layoutEntry() {
    var config = shell && shell.barConfig ? shell.barConfig : null
    var layout = config && config.layout ? config.layout : null
    if (!layout) return null
    var sections = ["left", "center", "right"]
    for (var s = 0; s < sections.length; s++) {
      var entries = layout[sections[s]]
      if (!entries) continue
      for (var i = 0; i < entries.length; i++) {
        if (entries[i] && entries[i].id === "io.github.labrat-0.omafade") return entries[i]
      }
    }
    return null
  }

  function classOf(toplevel) {
    if (!toplevel || !toplevel.lastIpcObject) return ""
    var obj = toplevel.lastIpcObject
    return String(obj["class"] || obj["initialClass"] || "")
  }

  // Only named sites count. Idle inhibit cannot tell a film from a muted
  // autoplay feed, and neither can Chromium's always-open audio stream.
  function isVideoClient(c) {
    if (!c) return false
    if (String(c.contentType || "") === "video") return true
    var cls = String(c["class"] || c.initialClass || "")
    var title = String(c.title || "")
    if (videoClassPattern.test(cls) || videoSitePattern.test(cls)) return true
    if (pipPattern.test(title)) return true
    // Ordinary browser windows follow the slider whatever tab is open; only
    // installed web apps are judged by their title.
    return pwaClassPattern.test(cls) && videoTitlePattern.test(title)
  }

  // The file is ours, but it is still re-checked on the way in: only hex
  // window addresses survive, levels are clamped integers, and anything else
  // is dropped, so a hand-edited file cannot reach a Hyprland command.
  function loadGuard(text) {
    var data = null
    text = String(text || "")
    if (text.length <= stateLimit) {
      try { data = JSON.parse(text) } catch (e) { data = null }
    }
    if (!data || typeof data !== "object") data = null
    var videos = ({})
    var kept = ({})
    if (data && data.videos && typeof data.videos === "object") {
      for (var v in data.videos) {
        var va = hexAddress(v)
        if (va && data.videos[v] === true) videos[va] = true
      }
    }
    if (data && data.levels && typeof data.levels === "object") {
      for (var l in data.levels) {
        var la = hexAddress(l)
        var n = Number(data.levels[l])
        if (la && isFinite(n)) kept[la] = Math.max(1, Math.min(100, Math.round(n)))
      }
    }
    videoAddresses = videos
    levels = kept
    var dl = data ? Number(data.defaultLevel) : 0
    defaultLevel = isFinite(dl) && dl >= 15 && dl <= 100 ? Math.round(dl) : 0
    if (data && data.globalBorderless === true) {
      globalBorderless = true
      applyGlobalBorder()
    }
    guardLoaded = true
    runGuard()
  }

  function saveGuard() {
    var text = JSON.stringify({ videos: videoAddresses, levels: levels, globalBorderless: globalBorderless, defaultLevel: defaultLevel })
    if (text === lastSaved || !guardLoaded) return
    if (!stateWritable || !homeOk || stateHelper === "" || text.length > stateLimit) return
    // One helper at a time; a change that lands mid-write is sent when it
    // exits, so only the newest state reaches the disk.
    if (saveProc.running) { stateDirty = true; return }
    stateDirty = false
    lastSaved = text
    saveProc.running = true
    saveProc.write(text)
    saveProc.stdinEnabled = false  // EOF: the helper reads to the end
  }

  function isVideoAddress(addr) {
    addr = hexAddress(addr)
    return addr !== "" && videoAddresses[addr] === true
  }

  function protectLines(addr) {
    return [
      propCall(addr, "opacity", "1"),
      propCall(addr, "opacity_override", "true"),
      propCall(addr, "opacity_inactive", "1"),
      propCall(addr, "opacity_inactive_override", "true"),
      propCall(addr, "opacity_fullscreen", "1"),
      propCall(addr, "opacity_fullscreen_override", "true"),
      propCall(addr, "opaque", "true"),
      propCall(addr, "no_blur", "unset")
    ]
  }

  function requestGuard() {
    guardTimer.restart()
  }

  function runGuard() {
    if (!guardLoaded) return
    if (guardProc.running) {
      guardTimer.restart()
      return
    }
    guardProc.running = true
  }

  function applyGuard(text) {
    var clients = null
    try { clients = JSON.parse(String(text || "")) } catch (e) { clients = null }
    if (!clients || clients.length === undefined) return
    var next = ({})
    var present = ({})
    var lines = ["do"]
    var remembered = Object.assign({}, levels)
    var known = ({})
    for (var i = 0; i < clients.length; i++) {
      var addr = hexAddress(clients[i].address)
      if (!addr) continue
      present[addr] = true
      known[addr] = true
      var isNew = knownSeeded && !knownAddresses[addr]
      if (isVideoClient(clients[i])) {
        next[addr] = true
        lines = lines.concat(protectLines(addr))
      } else if (videoAddresses[addr]) {
        lines = lines.concat(levelLines(addr, remembered[addr] !== undefined ? remembered[addr] : 100, false))
      } else if (isNew && defaultLevel > 0 && remembered[addr] === undefined) {
        remembered[addr] = defaultLevel
        lines = lines.concat(levelLines(addr, defaultLevel, false))
      }
    }
    knownAddresses = known
    knownSeeded = true
    var kept = ({})
    for (var key in remembered) if (present[key]) kept[key] = remembered[key]
    levels = kept
    videoAddresses = next
    saveGuard()
    updateTargetVideo()
    lines.push("end")
    if (lines.length > 2) enqueue(lines.join("\n"))
  }

  function updateTargetVideo() {
    var was = targetIsVideo
    targetIsVideo = isVideoAddress(targetAddress())
    if (targetIsVideo) {
      level = 100
      opaque = false
      pendingLevel = -1
    } else if (was) {
      requestRead(targetAddress())
    }
  }

  function toplevelValues() {
    var model = Hyprland.toplevels
    if (model && model.values && model.values.length !== undefined) return model.values
    return []
  }

  function toplevelByAddress(addr) {
    var want = hexAddress(addr)
    if (!want) return null
    var values = toplevelValues()
    for (var i = 0; i < values.length; i++) {
      if (addressOf(values[i]) === want) return values[i]
    }
    return null
  }

  function activatedToplevel() {
    var values = toplevelValues()
    for (var i = 0; i < values.length; i++) {
      if (values[i] && values[i].activated) return values[i]
    }
    return null
  }

  function liveAddress() {
    return addressOf(Hyprland.activeToplevel) || addressOf(activatedToplevel()) || focusedAddress
  }

  function targetAddress() {
    if (adjusting && pinnedAddress) return pinnedAddress
    return focusedAddress || liveAddress()
  }

  function windowList() {
    var model = Hyprland.toplevels
    var values = []
    if (model && model.values && model.values.length !== undefined) values = model.values
    else if (model && model.count !== undefined) {
      for (var n = 0; n < model.count; n++) {
        var item = model.get ? model.get(n) : null
        if (item) values.push(item)
      }
    }
    var out = []
    var seen = ({})
    for (var i = 0; i < values.length; i++) {
      var addr = addressOf(values[i])
      if (!addr || seen[addr]) continue
      seen[addr] = true
      out.push(addr)
    }
    return out
  }

  function rememberFocus() {
    var toplevel = Hyprland.activeToplevel || activatedToplevel()
    var addr = addressOf(toplevel)
    if (!addr) return focusedAddress
    focusedAddress = addr
    hasWindow = true
    windowTitle = String(toplevel.title || "")
    classText = classOf(toplevel)
    updateTargetVideo()
    return addr
  }

  // Quickshell's activeToplevel stays empty until a focus event arrives, and
  // on a fresh shell that event may already have happened. activewindowv2
  // carries the address directly; hyprctl fills in the title when it does not.
  function noteAddress(addr, title, className) {
    addr = hexAddress(addr)
    if (!addr) return ""
    // The open popup follows focus too, so clicking into another window
    // retargets it instead of leaving it on the one it was opened for.
    if (adjusting) {
      if (addr === pinnedAddress) return addr
      if (pendingLevel >= 0) flushLevel()
      pinnedAddress = addr
    }
    focusedAddress = addr
    hasWindow = true
    var match = toplevelByAddress(addr)
    windowTitle = String(title || (match ? match.title : "") || "")
    classText = String(className || (match ? classOf(match) : "") || "")
    updateTargetVideo()
    requestRead(addr)
    if (!windowTitle || !classText) seedFocus()
    return addr
  }

  function onFocusChanged() {
    if (adjusting) return
    var addr = rememberFocus()
    if (addr) requestRead(addr)
    else seedFocus()
  }

  readonly property var guardEvents: ({
    openwindow: true, closewindow: true, windowtitle: true, windowtitlev2: true,
    activewindowv2: true, fullscreen: true, changefloatingmode: true
  })

  function onHyprlandEvent(event) {
    if (!event || !event.name) return
    var name = String(event.name)
    if (guardEvents[name]) requestGuard()
    if (name === "configreloaded" && globalBorderless) applyGlobalBorder()
    if (name === "activewindowv2") noteAddress(event.data, "", "")
    else if (name === "activewindow" && !adjusting) onFocusChanged()
  }

  function seedFocus() {
    if (seedProc.running) return
    seedProc.running = true
  }

  function applyActiveJson(text) {
    var data = null
    try { data = JSON.parse(String(text || "")) } catch (e) { data = null }
    if (!data) return
    noteAddress(data.address, data.title, data["class"])
  }

  function pin() {
    var addr = liveAddress() || focusedAddress
    pinnedAddress = addr
    adjusting = addr !== ""
    if (addr) requestRead(addr)
    return addr
  }

  function unpin() {
    adjusting = false
    pinnedAddress = ""
    onFocusChanged()
  }

  function requestRead(addr) {
    addr = hexAddress(addr)
    if (!addr) return
    generation += 1
    if (readProc.running) {
      readAgain = true
      return
    }
    beginRead(addr)
  }

  // The address is checked here too and reaches the shell only as $1, never
  // as part of the script text.
  function beginRead(addr) {
    addr = hexAddress(addr)
    if (!addr) return
    readProc.token = addr + "|" + generation
    readProc.command = ["/usr/bin/bash", "-c",
      "printf 'opacity=%s\\nopaque=%s\\nborder=%s\\n' \"$(hyprctl getprop \"address:$1\" opacity)\" \"$(hyprctl getprop \"address:$1\" opaque)\" \"$(hyprctl getprop \"address:$1\" border_size)\"",
      "_", addr]
    readProc.running = true
  }

  function finishRead(token, text) {
    var parts = String(token || "").split("|")
    if (Number(parts[1]) !== generation) return
    if (parts[0] !== targetAddress()) return
    var opacity = NaN
    var forced = false
    var border = NaN
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim()
      if (line.indexOf("opacity=") === 0) opacity = parseFloat(line.slice(8))
      else if (line.indexOf("opaque=") === 0) forced = line.slice(7).trim() === "true"
      else if (line.indexOf("border=") === 0) border = parseFloat(line.slice(7))
    }
    if (!isFinite(opacity)) return
    borderless = border === 0
    if (isVideoAddress(parts[0])) {
      targetIsVideo = true
      level = 100
      opaque = false
      hasWindow = true
      return
    }
    level = Math.max(0, Math.min(100, Math.round(opacity * 100)))
    opaque = forced
    hasWindow = true
    lastError = ""
  }

  function propCall(addr, prop, value) {
    return "hl.dispatch(hl.dsp.window.set_prop({ window = " + quote("address:" + addr)
      + ", prop = " + quote(prop) + ", value = " + quote(value) + " }))"
  }

  function levelLines(addr, percent, forceOpaque) {
    if (percent >= 100 && !forceOpaque) return [
      propCall(addr, "opacity", "1"),
      propCall(addr, "opacity_override", "false"),
      propCall(addr, "opacity_inactive", "1"),
      propCall(addr, "opacity_inactive_override", "false"),
      propCall(addr, "opacity_fullscreen", "1"),
      propCall(addr, "opacity_fullscreen_override", "false"),
      propCall(addr, "opaque", "false"),
      propCall(addr, "no_blur", "unset")
    ]
    var amount = (Math.max(0, Math.min(100, percent)) / 100).toFixed(2)
    return [
      propCall(addr, "opacity", amount),
      propCall(addr, "opacity_override", "true"),
      propCall(addr, "opacity_inactive", amount),
      propCall(addr, "opacity_inactive_override", "true"),
      propCall(addr, "opacity_fullscreen", amount),
      propCall(addr, "opacity_fullscreen_override", "true"),
      propCall(addr, "opaque", forceOpaque ? "true" : "false"),
      // See-through means see-through: with Omarchy's animations on, blur
      // returns and would smear the desktop behind the window into a solid
      // look. A solid window keeps the theme's blur.
      propCall(addr, "no_blur", forceOpaque ? "unset" : "true")
    ]
  }

  // Video windows keep the requested level on file for later but stay solid.
  function scriptFor(addresses, percent, forceOpaque) {
    var lines = ["do"]
    var remembered = Object.assign({}, levels)
    for (var i = 0; i < addresses.length; i++) {
      var addr = hexAddress(addresses[i])
      if (!addr) continue
      remembered[addr] = percent
      if (isVideoAddress(addr)) lines = lines.concat(protectLines(addr))
      else lines = lines.concat(levelLines(addr, percent, forceOpaque))
    }
    levels = remembered
    saveGuard()
    lines.push("end")
    return lines.length > 2 ? lines.join("\n") : ""
  }

  function enqueue(script) {
    if (!script) return
    var next = writeQueue.slice()
    next.push(script)
    if (next.length > maxQueue) next = next.slice(next.length - maxQueue)
    writeQueue = next
    pump()
  }

  function pump() {
    if (writing || writeQueue.length === 0) return
    writing = true
    var script = writeQueue.join("\n")
    writeQueue = []
    evalProc.command = ["hyprctl", "eval", script]
    evalProc.running = true
  }

  function setLevel(percent, floor) {
    var addr = targetAddress()
    if (!addr) return "no-window"
    if (isVideoAddress(addr)) return "video"
    var next = clamp(percent, floor)
    level = next
    opaque = false
    hasWindow = true
    generation += 1
    pendingLevel = next
    writeTimer.restart()
    return String(next)
  }

  function flushLevel() {
    if (pendingLevel < 0) return
    var next = pendingLevel
    pendingLevel = -1
    var addr = targetAddress()
    if (!addr) return
    enqueue(scriptFor([addr], next, false))
  }

  function nudgeBy(direction, step, floor) {
    var current = opaque ? 100 : level
    var delta = Number(direction) < 0 ? -Math.abs(Number(step) || 5) : Math.abs(Number(step) || 5)
    return setLevel(current + delta, floor)
  }

  function toggleOpaque() {
    var addr = targetAddress()
    if (!addr) return "no-window"
    if (isVideoAddress(addr)) return "video"
    opaque = !opaque
    generation += 1
    pendingLevel = -1
    enqueue(propCall(addr, "opaque", opaque ? "true" : "false"))
    return opaque ? "opaque" : "clear"
  }

  // border_size 0 hides the frame; "unset" hands it back to the theme and any
  // window rule. Independent of the level, so videos may go borderless too.
  function borderLines(addresses, hide) {
    var lines = []
    for (var i = 0; i < addresses.length; i++) {
      var addr = hexAddress(addresses[i])
      if (addr) lines.push(propCall(addr, "border_size", hide ? "0" : "unset"))
    }
    return lines
  }

  // Turning it off reloads the config instead of guessing the theme's width.
  function applyGlobalBorder() {
    if (globalBorderless) enqueue("hl.config({ general = { border_size = 0 } })")
    else reloadProc.running = true
  }

  function toggleGlobalBorderless() {
    globalBorderless = !globalBorderless
    saveGuard()
    applyGlobalBorder()
    return globalBorderless ? "borderless" : "border"
  }

  function toggleBorderless() {
    var addr = targetAddress()
    if (!addr) return "no-window"
    borderless = !borderless
    generation += 1
    enqueue(["do"].concat(borderLines([addr], borderless), ["end"]).join("\n"))
    return borderless ? "borderless" : "border"
  }

  function resetWindow() {
    var addr = targetAddress()
    if (!addr) return "no-window"
    level = 100
    opaque = false
    borderless = false
    generation += 1
    pendingLevel = -1
    enqueue(scriptFor([addr], 100, false))
    enqueue(["do"].concat(borderLines([addr], false), ["end"]).join("\n"))
    return "100"
  }

  function applyAll(percent, floor) {
    var list = windowList()
    if (list.length === 0) return "no-window"
    var next = clamp(percent === undefined ? level : percent, floor)
    level = next
    opaque = false
    generation += 1
    pendingLevel = -1
    defaultLevel = next >= 100 ? 0 : next
    // "All windows" sets the level only. Borders stay with the global
    // borderless switch (or a window's own), so it never pins a border
    // override on windows that would then ignore the global switch.
    enqueue(scriptFor(list, next, false))
    return String(list.length)
  }

  function resetAll() {
    var list = windowList()
    if (list.length === 0) return "no-window"
    level = 100
    opaque = false
    borderless = false
    generation += 1
    pendingLevel = -1
    defaultLevel = 0
    saveGuard()
    enqueue(scriptFor(list, 100, false))
    enqueue(["do"].concat(borderLines(list, false), ["end"]).join("\n"))
    return String(list.length)
  }

  function statusText() {
    return JSON.stringify({
      address: targetAddress(),
      title: windowTitle,
      className: classText,
      level: level,
      opaque: opaque,
      borderless: borderless,
      globalBorderless: globalBorderless,
      defaultLevel: defaultLevel,
      video: targetIsVideo,
      videos: Object.keys(videoAddresses).length,
      windows: windowList().length,
      error: lastError
    })
  }

  function setFromIpc(percent) {
    return setLevel(percent, configuredInt("minimum", 15, 5, 80))
  }

  function nudgeFromIpc(direction) {
    return nudgeBy(direction, configuredInt("step", 5, 1, 25), configuredInt("minimum", 15, 5, 80))
  }

  function setDefaultLevel(percent) {
    var text = String(percent || "").trim()
    if (text === "off" || text === "0" || text === "100") defaultLevel = 0
    else {
      var n = Number(text)
      if (!isFinite(n)) return "usage: newwindows <15-100|off>"
      defaultLevel = clamp(n, configuredInt("minimum", 15, 5, 80))
      if (defaultLevel >= 100) defaultLevel = 0
    }
    saveGuard()
    return defaultLevel > 0 ? String(defaultLevel) : "off"
  }

  function allFromIpc(percent) {
    return applyAll(percent, configuredInt("minimum", 15, 5, 80))
  }

  IpcHandler {
    target: "io.github.labrat-0.omafade"

    function status(): string { return root.statusText() }
    function set(percent: string): string { return root.setFromIpc(percent) }
    function nudge(direction: string): string { return root.nudgeFromIpc(direction) }
    function force(): string { return root.toggleOpaque() }
    function borderless(): string { return root.toggleBorderless() }
    function borderlessall(): string { return root.toggleGlobalBorderless() }
    function reset(): string { return root.resetWindow() }
    function all(percent: string): string { return root.allFromIpc(percent) }
    function clear(): string { return root.resetAll() }
    // The level new windows start at, without touching open ones: 15-100, or off.
    function newwindows(percent: string): string { return root.setDefaultLevel(percent) }
  }

  Timer {
    id: guardTimer
    interval: 120
    repeat: false
    onTriggered: root.runGuard()
  }

  // Catches Super+Backspace and anything else that flips a video back.
  Timer {
    interval: 3000
    running: true
    repeat: true
    onTriggered: root.runGuard()
  }

  Timer {
    id: writeTimer
    interval: 40
    repeat: false
    onTriggered: root.flushLevel()
  }

  Timer {
    interval: 1500
    running: root.hasWindow && !root.adjusting
    repeat: true
    onTriggered: if (root.pendingLevel < 0 && !root.writing) root.requestRead(root.targetAddress())
  }

  Connections {
    target: Hyprland
    function onActiveToplevelChanged() { root.onFocusChanged() }
    function onRawEvent(event) { root.onHyprlandEvent(event) }
  }

  Component.onCompleted: {
    root.onFocusChanged()
    if (root.homeOk && root.stateHelper !== "") loadProc.running = true
    else root.loadGuard("")
  }

  Process {
    id: seedProc
    command: ["hyprctl", "activewindow", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyActiveJson(text)
    }
  }

  Process {
    id: guardProc
    command: ["hyprctl", "clients", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyGuard(text)
    }
  }

  Process {
    id: loadProc
    command: root.stateCommand.concat(["read"])
    clearEnvironment: true
    environment: ({ "HOME": root.home })
    stdout: StdioCollector { id: loadOut; waitForEnd: true }
    onExited: function(code) {
      if (code !== 0) root.stateWritable = false
      root.loadGuard(code === 0 ? loadOut.text : "")
    }
  }

  Process {
    id: reloadProc
    command: ["hyprctl", "reload"]
  }

  Process {
    id: saveProc
    command: root.stateCommand.concat(["write"])
    clearEnvironment: true
    environment: ({ "HOME": root.home })
    stdinEnabled: true
    onExited: function(code) {
      saveProc.stdinEnabled = true  // re-arm for the next launch
      if (code !== 0) { root.stateWritable = false; root.stateDirty = false; return }
      if (root.stateDirty) { root.lastSaved = ""; root.saveGuard() }
    }
  }

  Process {
    id: readProc
    property string token: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.finishRead(readProc.token, text)
    }
    onExited: function() {
      if (!root.readAgain) return
      root.readAgain = false
      var addr = root.targetAddress()
      if (addr) root.beginRead(addr)
    }
  }

  Process {
    id: evalProc
    property string stderrText: ""
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: evalProc.stderrText = String(text || "")
    }
    onExited: function(exitCode) {
      root.writing = false
      var err = evalProc.stderrText.trim()
      evalProc.stderrText = ""
      if (exitCode !== 0 || err.indexOf("error:") !== -1)
        root.lastError = err || ("hyprctl exited " + exitCode)
      else if (root.pendingLevel < 0)
        root.lastError = ""
      root.pump()
    }
  }

  // Every process this service starts has a deadline: SIGTERM at `budget`
  // seconds, SIGKILL three seconds later, and three seconds after that the
  // service stops waiting and runs `abandoned()` so its queue moves on. A
  // stalled compositor call therefore cannot hold later requests forever.
  component ProcWatch: Timer {
    id: watch
    required property var proc
    property string label: ""
    property int budget: 5
    property int ticks: 0
    signal abandoned()
    interval: 1000
    repeat: true
    running: proc.running
    onRunningChanged: ticks = 0
    onTriggered: {
      ticks += 1
      if (ticks === budget) {
        root.lastError = label + " timed out"
        proc.signal(15)
      } else if (ticks === budget + 3) {
        proc.signal(9)
      } else if (ticks >= budget + 6) {
        proc.running = false
        watch.abandoned()
      }
    }
  }

  ProcWatch {
    proc: evalProc
    label: "hyprctl eval"
    onAbandoned: { root.writing = false; root.pump() }
  }
  ProcWatch { proc: readProc; label: "hyprctl getprop" }
  ProcWatch { proc: guardProc; label: "hyprctl clients" }
  ProcWatch { proc: seedProc; label: "hyprctl activewindow" }
  ProcWatch { proc: reloadProc; label: "hyprctl reload" }
  ProcWatch {
    proc: loadProc
    label: "state helper"
    budget: 10
    onAbandoned: { root.stateWritable = false; if (!root.guardLoaded) root.loadGuard("") }
  }
  ProcWatch {
    proc: saveProc
    label: "state helper"
    budget: 10
    onAbandoned: { saveProc.stdinEnabled = true; root.stateWritable = false; root.stateDirty = false }
  }
}
