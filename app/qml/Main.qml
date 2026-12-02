import QtCore
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Window
import QtQuick.Layouts
import KVJ

// The operator's one window, a player first: a top bar (in the title bar's row
// on macOS) with the light or dark look, and under
// it the canvas, all on one plain ground: the board (the picture, made and
// seen in one place, the panel of stickers, words and reactions and effects
// out at its right when wanted; the window's one picture, no output monitor
// beside it), at the far right smart following's keys, the Sets and their entries in a drawer over its left
// side; across the whole foot the player's timeline, its one track with the
// cursor's and listening's previews over it. While smart following is on it plays the
// picture from the music (where, and how fast) and the player's own keys rest;
// paused or stopped, the player carries on from there. The projection window
// shows only the picture.
ApplicationWindow {
    id: app
    // The picture over the timeline; the other bars float over the picture.
    // Laid out on the screen at start (fitToScreen).
    width: 1280
    height: 720
    // Never so small that the timeline over its foot has to leave out any
    // of its keys, and no larger.
    minimumWidth: Math.ceil(timeline.leastWidth)
    minimumHeight: Math.round(minimumWidth / Math.max(0.2, desk.aspect) + footH)
    visible: true
    title: "SyncVJ Player"
    color: Theme.bg
    font.pixelSize: Theme.size
    palette.window: Theme.bg
    palette.windowText: Theme.text
    palette.base: Theme.inset
    palette.text: Theme.text
    palette.button: Theme.raised
    palette.buttonText: Theme.text
    palette.highlight: Theme.line
    palette.highlightedText: Theme.text
    palette.toolTipBase: Theme.raised
    palette.toolTipText: Theme.text
    palette.mid: Theme.line
    palette.dark: Theme.muted

    readonly property var sets: Engine.document.sets || []
    property string setId: ""
    readonly property var currentSet: {
        for (const s of sets)
            if (s.id === setId)
                return s
        return sets.length ? sets[0] : null
    }
    readonly property var entries: currentSet ? currentSet.entries : []
    // One track: every entry placed is on it (track 0; `e.track || 0` since
    // the engine may leave it out), and this window's player plays it.
    function isMain(e) { return (e.track || 0) === 0 }
    readonly property var mainEntries: entries.filter(app.isMain)
    // The engine's number of the one track, for Engine.start.
    readonly property int followTrack: 0
    readonly property var view: Engine.view
    readonly property string phase: view.phase || ""
    readonly property bool running: ["indexing", "permission", "listening", "matched", "searching"].indexOf(phase) >= 0
    readonly property var match: Engine.matched && Engine.matched.entry ? Engine.matched : null
    property var lastMatch: null
    // Smart following is on. Its two helpers (Assistants) pause on their own:
    // 对速 keeps the speed with the music, 跳转 moves the picture to where the
    // music is. With both at work following draws the picture once it has found
    // the music; with one paused the player draws it and the other helper steers
    // the player (steer()); with both paused it only listens.
    readonly property bool following: running
    property bool tempoPaused: false
    property bool jumpPaused: false
    readonly property bool followPaused: tempoPaused && jumpPaused
    readonly property bool aiLeads: following && !followPaused
    readonly property bool aiPicture: aiLeads && !tempoPaused && !jumpPaused && !!match
    // Following leads the picture.
    readonly property bool aiMain: aiPicture
    // The player following steers and hands back to.
    readonly property var followedPlayer: transport
    readonly property bool manual: !aiLeads
    // The player's keys no helper at work owns: the speed while 对速 is paused,
    // play and seeking while 跳转 is.
    readonly property bool manualTempo: manual || tempoPaused
    readonly property bool manualSeek: manual || jumpPaused
    // Something on the followed track to follow that can be heard: a silent
    // entry is never followed.
    readonly property bool canStart: !running && !!currentSet && entries.some(e => e.enabled !== false && !e.silent && (e.track || 0) === followTrack) && !Engine.importing
    // The engine's rule (core/engine/src/runtime.rs): further than this from the
    // followed position is a jump, closer is followed by speed.
    readonly property real jumpSeconds: 2.5
    // 跳转 is paused, 对速 at work, and the music is not where the picture is:
    // the speed is left as it was, since the music's says nothing about it.
    property bool musicAway: false
    readonly property var devices: Engine.devices
    readonly property var device: strip.device
    // Adding never waits for a Set: the first files make "Set 1".
    // Following runs on: what is placed meanwhile is indexed beside it.
    readonly property bool editable: !Engine.importing
    // A recording input (a microphone) hears the room: 现场模式 starts on for it
    // and off for captured audio; the operator may switch it either way.
    readonly property bool microphone: !!device && device.kind === "input"
    // The system title bar the top bar stands in for (main.cpp, macOS): room for
    // the window's keys at its left, and its height; 0 where the system keeps it.
    property real titleInset: 0
    property real titleHeight: 0
    // The bars float over the picture, each at its edge of the window, out
    // while the pointer is at that edge or over the bar (Reveal): the top bar
    // (on macOS with the window's own buttons), the timeline at the foot. Where the pointer
    // is over the window, kept by the watch over it (edgeHover).
    property point pointer
    property bool pointerIn: false
    function updateBars() {
        topReveal.update()
    }
    // Every bar out at once (a development aid, `bars 1`).
    property bool barsForced: false
    onBarsForcedChanged: updateBars()
    property bool windowKeysShown: topReveal.shown || visibility === Window.FullScreen
    // The timeline's height as sized by its top edge; at its least below that.
    property real bottomHeight: 0
    Settings {
        category: "layout"
        property alias bottomHeight: app.bottomHeight
    }
    property bool titleReachesContent: false

    // The player's keys, always on: ←/→, A/D or 4/6 on
    // the number pad, held, play the picture at 0.7 or 1.5 of its speed until
    // let go (never a jump; paused, a press steps a second); ↑/↓, W/S or 8/2
    // change the speed by 1%; Enter plays from the timeline's cursor; − and =
    // zoom the timeline out and in, \ shows the whole Set, as in Premiere.
    // None while words are typed.
    // Space plays, or pauses when pressed twice (Timeline's play key).
    readonly property bool keysOn: true
    readonly property bool typing: !!activeFocusItem && typeof activeFocusItem.selectedText === "string"
    // They work from the projection window too (it takes the focus when it
    // opens).
    readonly property bool keysLive: keysOn && !typing

    // The player, for the desk and its timeline: what the picture shows, from
    // whichever leads, and the keys that move it.
    readonly property alias transport: transport
    readonly property var shownEntry: aiMain ? match.entry : transport.entry
    readonly property real shownDuration: shownEntry ? shownEntry.duration : 0
    readonly property real shownTempo: aiMain ? match.rate : transport.tempo
    // What it plays at this moment: the tempo, bent while a nudge key is held.
    readonly property real shownSpeed: aiMain ? match.rate : transport.speed
    property real playhead: 0
    // The Set the picture comes from. Opening another Set leaves it playing
    // there, effects and speed included: the other Set's timeline is parked,
    // paused at its start, until something of it is played (Enter, 跳至
    // or its play key), and coming back to this Set shows the player again.
    readonly property var playingSet: {
        const id = shownEntry ? shownEntry.id : ""
        for (const s of sets)
            if (s.entries.some(e => e.id === id))
                return s
        return null
    }
    // The main track's, for the player (see isMain).
    readonly property var playingEntries: (playingSet ? playingSet.entries : entries).filter(app.isMain)
    readonly property bool parked: !!playingSet && !!currentSet && playingSet.id !== currentSet.id
    // The one 渐变 (the timeline's slider): every jump, by hand or by
    // following, and every 上屏 dissolves for fadeMs; 0 cuts straight.
    readonly property bool fadeOn: fadeMs > 0
    Binding {
        target: Switcher
        property: "fadeMs"
        value: app.fadeMs
    }
    // At the end of the Set's last entry: start over from its first entry, or
    // stop on the last frame.
    property bool loopOn: false
    property int fadeMs: 400
    // The window's picture at 24 frames a second, not at the video's own
    // (播放设置, the 渐变 key's popover); the projection's is the output's.
    property bool lowFrameRate: false

    onMatchChanged: {
        if (match)
            lastMatch = match
        steer()
    }
    onFollowingChanged: {
        if (!following) {
            tempoPaused = false
            jumpPaused = false
        }
    }
    // Following let go of the picture: the player carries on from the same
    // frame at the same speed.
    onAiPictureChanged: if (!aiPicture) takeOver()
    // Following stopped (or only listens): the speed is the operator's own
    // again, once the player has taken the picture over.
    onAiLeadsChanged: if (!aiLeads) Qt.callLater(giveTempoBack)
    onEntriesChanged: {
        if (app.exchanging)
            Qt.callLater(app.finishExchange)
        Qt.callLater(app.switchAfterReplace)
        cue()
    }

    function takeOver() {
        const p = app.followedPlayer
        const m = app.lastMatch
        if (!m)
            return
        const at = m.position + (Engine.clockMs() - m.clock_at_ms + strip.offsetMs) / 1000 * m.rate
        p.tempo = Math.max(p.minTempo, Math.min(p.maxTempo, m.rate))
        p.load(m.entry, at, true)
        app.tick()
    }
    function giveTempoBack() {
        const p = app.followedPlayer
        if (app.aiLeads || p.tempo === p.ownTempo)
            return
        p.setTempo(p.ownTempo)
    }
    // One helper paused: the player has the picture and the helper at work moves
    // it, measured against the picture itself.
    function steer() {
        const p = app.followedPlayer
        app.musicAway = false
        if (!app.aiLeads || app.aiPicture || !app.match)
            return
        const m = app.match
        const music = m.position + (Engine.clockMs() - m.clock_at_ms + strip.offsetMs) / 1000 * m.rate
        const near = !!p.entry && p.entry.id === m.entry.id
                     && Math.abs(p.now() - music) < app.jumpSeconds
        if (app.tempoPaused) {
            // Jumps only, at the player's speed: once the picture is a jump
            // away from the music (or on another entry), it goes there.
            if (!near) {
                p.load(m.entry, music, true)
                app.tick()
            }
        } else if (near) {
            // Speed only, never a jump: followed, small corrections included,
            // while the music is where the picture is and the picture plays.
            if (p.playing) {
                p.tempo = Math.max(p.minTempo, Math.min(p.maxTempo, m.rate))
                p.anchor(music)
            }
        } else {
            app.musicAway = true
        }
    }
    // 开始监听 listens with both helpers paused: following judges where the
    // music is (its panel shows it) and the player keeps the picture. 开始跟随
    // sets both to work, listening first if it was not.
    function listen() {
        app.tempoPaused = app.jumpPaused = true
        Engine.start(app.currentSet.id, app.device ? app.device.id : "auto", strip.channel, strip.roomMode, app.followTrack)
    }
    function follow() {
        app.tempoPaused = app.jumpPaused = false
        if (!app.following)
            Engine.start(app.currentSet.id, app.device ? app.device.id : "auto", strip.channel, strip.roomMode, app.followTrack)
    }
    // 跳至此处: the player goes once to where following hears the music.
    // 画面偏移 (kept by 声学追踪's column), for the timeline's listening preview.
    readonly property real offsetMs: strip.offsetMs
    function jumpToMatch() {
        const p = app.followedPlayer
        const m = app.match
        if (!m || !app.manualSeek)
            return
        p.load(m.entry, m.position + (Engine.clockMs() - m.clock_at_ms + strip.offsetMs) / 1000 * m.rate, true)
        app.tick()
    }
    function resetTempo() {
        if (app.manualTempo)
            transport.setTempo(1)
    }
    // Something on the screen from the start: the first entry of the main
    // track that is on, paused.
    function cue() {
        // (On the first entries change the bindings above may not have run yet.)
        const first = (app.mainEntries || []).find(e => e.enabled !== false)
        if (!transport.entry && first)
            transport.load(first, 0, false)
    }
    // That entry from `at` seconds: a seek within the one shown keeps playing or
    // paused as it was; another entry starts playing.
    function play(entry, at) {
        if (!app.manualSeek)
            return
        if (transport.entry && transport.entry.id === entry.id)
            transport.seek(at)
        else
            transport.load(entry, at, true)
        app.tick()
    }
    function toggle() {
        if (!app.manualSeek)
            return
        transport.toggle()
        app.tick()
    }
    // The track coming onto the picture while paused (a quick cut, [, 跳转置顶,
    // 上屏, dragged in while following) starts playing. What is on the picture
    // as KVJ starts is only noted.
    property var shownBefore: null
    function noteShown() {
        app.shownBefore = Switcher.loaded ? Switcher.shownSourcesOf(Switcher.program) : null
    }
    Connections {
        target: Switcher
        function onLoadedChanged() { app.noteShown() }
        function onProgramChanged() { app.playShown() }
    }
    function playShown() {
        const before = app.shownBefore
        if (!before)
            return
        const now = Switcher.shownSourcesOf(Switcher.program)
        app.shownBefore = now
        if (now.indexOf("track:0") >= 0 && before.indexOf("track:0") < 0
                && app.manualSeek && transport.entry && !transport.playing) {
            transport.toggle()
            app.tick()
        }
    }
    function seekBy(seconds) {
        if (!app.manualSeek || !transport.entry)
            return
        transport.seek(transport.now() + seconds)
        app.tick()
    }
    function nudgeTempo(step) {
        if (app.manualTempo)
            transport.setTempo(transport.tempo + step)
    }
    // The picture ahead (direction > 0) or back by playing faster or slower
    // until `letGo` (or for `ms`), instead of a jump.
    function nudge(direction, ms) {
        if (!app.manualSeek || !app.manualTempo || !transport.entry)
            return
        transport.nudge(direction, ms || 0)
        app.tick()
    }
    // A nudge key let go (main.cpp sees the release; 0 when the app loses the
    // keyboard, which would never hear it).
    // The pointer pressed and let go anywhere in this window (main.cpp's
    // PointerWatch, before what is under it has the event): the board puts
    // its 还原 / ✓ where a change to it is let go.
    function pointerPressed(p) {
        mixer.pointerPressed(p)
    }
    function pointerReleased(p) {
        mixer.pointerReleased(p)
    }
    function letGo(direction) {
        transport.letGo(direction)
    }
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state !== Qt.ApplicationActive)
                app.letGo(0)
        }
    }
    // The entry after `id` that is on, from its start; past the last one, the
    // first that is on.
    function nextOn(id) {
        const list = app.playingEntries
        const i = list.findIndex(e => e.id === id)
        for (let k = 1; k <= list.length; ++k) {
            const e = list[(i + k) % list.length]
            if (e.id !== id && e.enabled !== false)
                return e
        }
        return null
    }
    // The entry on the screen is turned off (confirmed in the sidebar): the
    // picture goes on to the next one that is on, with the dissolve if it is
    // on; with none left it stops there. Following finds its own way.
    function dropPlaying(id) {
        const next = app.nextOn(id)
        Engine.enableEntries((app.playingSet || app.currentSet).id, [id], false)
        if (!app.manualSeek || !transport.entry || transport.entry.id !== id)
            return
        if (next)
            transport.load(next, 0, true)
        else
            transport.setPlaying(false)
        app.tick()
    }
    // Another Set is chosen: listening and following stop at once (they hear
    // for the Set they started on), and the player carries the picture on.
    function chooseSet(id) {
        if (app.currentSet && app.currentSet.id === id)
            return
        if (app.running)
            Engine.stop()
        app.setId = id
    }
    // The playhead for the timeline; at the end of an entry the player goes on
    // to the next one in its Set that is on.
    function tick() {
        if (app.aiMain) {
            app.playhead = Math.max(0, Math.min(app.shownDuration, app.match.position
                                    + (Engine.clockMs() - app.match.clock_at_ms + strip.offsetMs) / 1000 * app.match.rate))
            return
        }
        app.playhead = transport.now()
        if (transport.playing && transport.duration > 0 && app.playhead >= transport.duration - 0.03) {
            const list = app.playingEntries
            const i = list.findIndex(e => e.id === transport.entry.id)
            const next = i >= 0 ? list.slice(i + 1).find(e => e.enabled !== false) : null
            const first = app.loopOn ? list.find(e => e.enabled !== false) : null
            if (next || first) {
                transport.cut()
                transport.load(next || first, 0, true)
            } else {
                transport.setPlaying(false)
            }
            app.playhead = transport.now()
        }
    }

    // Development aid, through KVJ_DEV_DIR/cmd (main.cpp): drive the player
    // from a shell. "play <entry no.> <seconds>", "pause", "resume", "tempo
    // <rate>", "fade <ms>" (0 = off), "listen", "follow", "here", "stop", "hold [tempo|jump]";
    // on the timeline "zoom <factor> <x>", "mark <x>" (x in px
    // along the strip), "jump"; "post <px> <py> <words>" posts a sticker of
    // words and chooses it; "nudge <±1> <ms>" holds a nudge key that long;
    // "drop" turns the entry on the screen off as the sidebar's confirmed
    // second press does; "effect <key> <0–1>" sets an effect, "swap <a> <b>"
    // swaps two of the rail's places (Live.layout); "set <no.>" chooses that Set as the sidebar does;
    // "add" opens 素材 (AddPop).
    // "boardzoom <0.4–1>" sizes the board's view;
    // "dragsim X Y | off" shows the track rows as a drag at (X, Y) would.
    // "cc <number> <value>" acts as the controller's control change would,
    // "midi" answers the controller's state.
    function devCommand(line) {
        const w = String(line).trim().split(/\s+/)
        switch (w[0]) {
        case "play": app.play(app.mainEntries[Math.max(0, Number(w[1] || 1) - 1)], Number(w[2] || 0)); transport.setPlaying(true); break
        case "pause": transport.setPlaying(false); break
        case "resume": transport.setPlaying(true); break
        case "tempo": transport.setTempo(Number(w[1])); break
        case "fade": app.fadeMs = Math.max(0, Number(w[1]) || 0); break
        case "listen": app.listen(); break
        case "follow": app.follow(); break
        case "here": app.jumpToMatch(); break
        case "stop": Engine.stop(); break
        case "hold":
            if (w[1] === "tempo")
                app.tempoPaused = !app.tempoPaused
            else if (w[1] === "jump")
                app.jumpPaused = !app.jumpPaused
            else
                app.tempoPaused = app.jumpPaused = !app.followPaused
            break
        case "zoom": timeline.zoomAt(Number(w[2] || 0), Number(w[1])); break
        case "mark": timeline.setMark(Number(w[1])); break
        case "jump": timeline.jump(); break
        case "nudge": app.nudge(Number(w[1] || 1), Number(w[2] || 1000)); break
        case "drop": if (transport.entry) app.dropPlaying(transport.entry.id); break
        case "effect": Live.setLevel(w[1], Number(w[2] || 0)); break
        case "swap": Live.swapPlaces(Number(w[1]), Number(w[2])); break
        case "set": if (app.sets[Number(w[1] || 1) - 1]) app.chooseSet(app.sets[Number(w[1] || 1) - 1].id); break
        case "post": mixer.chosenSid = Live.post({ kind: "text", text: w.slice(3).join(" "), name: "", px: Number(w[1]), py: Number(w[2]), size: 0.15 }); break
        case "apply": Switcher.apply(); break
        case "mixfollow": Switcher.follow = Number(w[1] || 0) > 0; break
        case "line": if (mixer.selected < 0) mixer.selected = 0; mixer.addLine(); break
        case "pick": mixer.selected = Number(w[1] || 0); break
        case "fill": mixer.fill(Math.max(0, mixer.selected)); break
        case "revert": Switcher.revert(); break
        case "add": app.openAdd(timeline.addKey); break
        case "boardzoom": mixer.setZoom(Number(w[1] || 1)); break
        // Every bar out (1) or back to the pointer (0).
        case "bars": app.barsForced = Number(w[1] || 0) > 0; break
        case "dragsim":
            timeline.dropTitle = "测试.mp4"
            timeline.dragWidth = timeline.width
            timeline.dragX = Number(w[1] || 0)
            timeline.dragY = Number(w[2] || 0)
            timeline.dragging = w[1] !== undefined && w[1] !== "off"
            break
        case "noline": Switcher.setMask(Math.max(0, mixer.selected), { lines: [] }); break
        case "cc": {
            const v = Number(w[2] || 0)
            const was = app.devCc[w[1]] || 0
            app.devCc[w[1]] = v
            Live.midiLink.onControl(0, Number(w[1]), v, was === 0 && v > 0 ? 1 : 0, was > 0 && v === 0 ? 1 : 0)
            break
        }
        case "midi":
            return JSON.stringify({ enabled: Midi.enabled, devices: Midi.devices, daw: Midi.dawMode,
                                    faders: Live.faders, knobs: Live.knobs, level: Live.level, steps: Live.steps,
                                    rows: [0, 1, 2, 3, 4, 5, 6, 7].map(i => Live.knobKey(i) + "|" + Live.faderKey(i)) })
        default: return "unknown"
        }
        app.tick()
        return "ok"
    }

    // The last value each "cc" dev command gave.
    property var devCc: ({})

    // Files into the Set shown: into its library (the drawer's keys and
    // drops), or placed on a track (dropped on the timeline; `track` set).
    function addUrls(urls, track) {
        if (!urls || urls.length === 0 || !app.editable)
            return
        if (!app.currentSet)
            Engine.createSet("Set " + (app.sets.length + 1))
        if (app.currentSet)
            Engine.importUrls(app.currentSet.id, urls, track === undefined ? 0 : track, track !== undefined)
    }
    // The drawer is the Set's library; an entry is on the timeline once it
    // is placed on a track (it is then on, and followed if the track is).
    function placeOn(ids, track) {
        for (const set of app.sets) {
            const mine = ids.filter(id => set.entries.some(e => e.id === id))
            if (!mine.length)
                continue
            // An edit, after what is on the track, in the order dropped (one
            // placed on the other track gets a copy here: the same video may
            // play on both).
            if (app.editable) {
                Engine.placeEntries(set.id, mine, track)
                continue
            }
            // While following runs only turning on works: those of this track.
            const off = mine.filter(id => set.entries.some(e => e.id === id && (e.track || 0) === track && e.enabled === false))
            if (off.length)
                Engine.enableEntries(set.id, off, true)
        }
    }
    // Entries off their track, back to the library: a copy (the same file
    // also elsewhere in the library) goes, once editing is allowed.
    function takeOffTrack(set, ids) {
        const twin = id => {
            const e = set.entries.find(e => e.id === id)
            return !!e && set.entries.some(o => o.id !== id && o.path === e.path)
        }
        const copies = app.editable ? ids.filter(twin) : []
        for (const id of copies)
            Engine.removeEntry(set.id, id)
        const rest = ids.filter(id => copies.indexOf(id) < 0)
        if (rest.length)
            Engine.enableEntries(set.id, rest, false)
    }
    // Dropped from the drawer (or the Finder) onto a track: what was on it
    // goes back to the library and the drop takes its place, as a record put
    // on a deck; while following too (what is placed is indexed beside it).
    function replaceOn(ids, track) {
        const gone = app.placedOn(track).map(e => e.id).filter(id => ids.indexOf(id) < 0)
        if (gone.length && app.currentSet)
            app.takeOffTrack(app.currentSet, gone)
        const first = app.entries.find(e => e.id === ids[0])
        if (first)
            app.switchWhenPlaced(track, String(Engine.fileUrl(first.path)))
        app.placeOn(ids, track)
    }
    // After a replace the track's player goes straight to the first of what
    // was dropped, playing on if it played (what played before is no longer
    // on the track, and would otherwise stay on screen till it ended); once
    // the engine has it placed (an import takes a moment).
    property var replacing: null  // { track, url, playing }
    function trackPlayer(t) {
        return transport
    }
    function switchWhenPlaced(track, url) {
        app.replacing = { track: track, url: url, playing: app.trackPlayer(track).playing }
        app.switchAfterReplace()
    }
    function switchAfterReplace() {
        const w = app.replacing
        if (!w)
            return
        const e = app.placedOn(w.track).find(e => String(Engine.fileUrl(e.path)) === w.url)
        if (!e)
            return
        app.replacing = null
        const p = app.trackPlayer(w.track)
        if (!p.entry || p.entry.id !== e.id)
            p.load(e, 0, w.playing)
    }
    function replaceWithFiles(urls, track) {
        if (!urls || urls.length === 0 || !app.editable)
            return
        const gone = app.placedOn(track).map(e => e.id)
        if (gone.length && app.currentSet)
            app.takeOffTrack(app.currentSet, gone)
        app.addUrls(urls, track)
    }
    // An entry on the track exchanged for another file, in its place: the
    // file comes in after the track's last entry, is moved where the entry
    // was once the engine has it, and the entry goes back to the library.
    property var exchanging: null  // { set, old, url, track }
    function replaceEntry(id, url) {
        const set = app.sets.find(set => set.entries.some(e => e.id === id))
        const old = set ? set.entries.find(e => e.id === id) : null
        if (!old || !/\.(mp4|m4v|mkv|mov|webm)$/i.test(String(url)))
            return
        app.exchanging = { set: set.id, old: id, url: String(url), track: old.track || 0 }
        app.dropFilesOn([String(url)], old.track || 0, true)
        Qt.callLater(app.finishExchange)
    }
    function finishExchange() {
        const w = app.exchanging
        if (!w)
            return
        const fresh = app.placedOn(w.track).find(e => e.id !== w.old && String(Engine.fileUrl(e.path)) === w.url)
        if (!fresh)
            return
        app.exchanging = null
        Engine.moveEntry(w.set, fresh.id, w.old)
        app.takeOff(w.old)
    }
    // An entry one place earlier (-1) or later (+1) on its track.
    function moveEntryBy(id, step) {
        const set = app.sets.find(set => set.entries.some(e => e.id === id))
        if (!set)
            return
        const e = set.entries.find(e => e.id === id)
        const line = app.placedOn(e.track || 0)
        const at = line.findIndex(x => x.id === id)
        const to = at + step
        if (at < 0 || to < 0 || to >= line.length)
            return
        // Before the one now at `to` (moving left), or before the one after it
        // (moving right; none: to the end).
        const before = step < 0 ? line[to].id : (to + 1 < line.length ? line[to + 1].id : "")
        Engine.moveEntry(set.id, id, before)
    }
    // Back to the library only.
    function takeOff(id) {
        for (const set of app.sets)
            if (set.entries.some(e => e.id === id))
                app.takeOffTrack(set, [id])
    }
    // A track's entries on the timeline (placed).
    function placedOn(track) {
        return app.entries.filter(e => (e.track || 0) === track && e.enabled !== false)
    }
    // A double-click in the drawer: after what is on the track.
    function placeAnywhere(ids) {
        app.placeOn(ids, 0)
    }

    // —— The files at the left (Library) ——
    // Each library entry by its file's URL (the same file may be in it more
    // than once: one placed on each track).
    readonly property var entriesByUrl: {
        const out = {}
        for (const e of app.entries) {
            const u = String(Engine.fileUrl(e.path))
            ;(out[u] = out[u] || []).push(e)
        }
        return out
    }
    // The tracks a file is placed on.
    function placedTracksOf(url) {
        return (app.entriesByUrl[url] || []).filter(e => e.enabled !== false).map(e => e.track || 0)
                                            .filter((t, i, all) => all.indexOf(t) === i).sort()
    }
    // The folders the library's videos are in, outermost only: where the
    // file list starts the first time.
    function libraryFolders() {
        const dirs = []
        for (const u of Object.keys(app.entriesByUrl)) {
            const d = u.substring(0, u.lastIndexOf("/"))
            if (dirs.indexOf(d) < 0)
                dirs.push(d)
        }
        dirs.sort()
        return dirs.filter(d => !dirs.some(o => o !== d && d.startsWith(o + "/")))
    }
    // Video files onto `track`: after what is on it (`append`), or in its
    // place. A file already in the library is placed as that entry; the
    // others are imported.
    function dropFilesOn(urls, track, append) {
        const list = Array.prototype.slice.call(urls || []).map(u => String(u)).filter(u => /\.(mp4|m4v|mkv|mov|webm)$/i.test(u))
        if (!list.length)
            return
        const known = [], fresh = []
        for (const u of list) {
            const mine = app.entriesByUrl[u] || []
            const e = mine.find(e => (e.track || 0) === track) || mine[0]
            if (e)
                known.push(e.id)
            else
                fresh.push(u)
        }
        if (!append) {
            const gone = app.placedOn(track).map(e => e.id).filter(id => known.indexOf(id) < 0)
            if (gone.length && app.currentSet)
                app.takeOffTrack(app.currentSet, gone)
            app.switchWhenPlaced(track, list[0])
        }
        if (known.length)
            app.placeOn(known, track)
        if (fresh.length)
            app.addUrls(fresh, track)
        app.noteRecent(list)
    }
    // A double-click on videos at the left: after what is on the track.
    function filesAnywhere(urls) {
        app.dropFilesOn(urls, 0, true)
    }
    // KVJ keeps one library of videos (the engine's first Set): an older
    // document with several is made one, an empty one gets its library.
    function oneLibrary() {
        if (app.running || Engine.importing)
            return
        if (app.sets.length === 0)
            Engine.createSet("素材库")
        else if (app.sets.length > 1)
            Engine.mergeSets()
        else
            app.oneTrack()
    }
    // KVJ has one track: what an older document kept on a second one (画面 2)
    // is moved onto it, after what it holds.
    function oneTrack() {
        const s = app.currentSet
        const others = s ? s.entries.filter(e => (e.track || 0) !== 0).map(e => e.id) : []
        if (others.length)
            Engine.setTrack(s.id, others, 0)
    }
    Connections {
        target: Engine
        function onDocumentChanged() { Qt.callLater(app.oneLibrary) }
    }
    function clock(seconds, tenths) {
        const s = Math.max(0, seconds)
        const m = Math.floor(s / 60)
        const rest = s - m * 60
        const text = tenths ? rest.toFixed(1) : Math.floor(rest).toString()
        return m + ":" + (rest < 10 ? "0" : "") + text
    }
    function phaseText(p) {
        switch (p) {
        case "indexing": return "建立索引 " + (view.indexed || 0) + "/" + (view.total || 0)
        case "permission": return "等待录音权限"
        case "listening": return "监听中"
        case "matched": return "跟随中"
        case "searching": return "重新检索"
        case "prepared": return "索引就绪"
        case "failed": return "失败"
        case "stopped": return "已停止"
        default: return ""
        }
    }

    // No screen goes dark and no computer sleeps while the picture is out or
    // the music is heard: nobody touches the computer during a show.
    Binding {
        target: Engine
        property: "keepAwake"
        value: projection.visible || projection.waiting || app.running
    }
    Transport {
        id: transport
    }
    Timer {
        interval: 50
        repeat: true
        running: app.visible
        onTriggered: app.tick()
    }
    Projection {
        id: projection
        guarded: !app.quitting
        // The desk's preview is up whenever this window is.
        previewing: app.visible && app.visibility !== Window.Minimized
        entry: app.shownEntry
        position: app.aiMain ? app.match.position : transport.position
        rate: app.aiMain ? app.match.rate : transport.rate
        clockAtMs: app.aiMain ? app.match.clock_at_ms : transport.clockAtMs
        offsetMs: app.aiMain ? strip.offsetMs : 0
        // Paused, the picture is being set up by hand: it cuts, never dissolves.
        fadeMs: app.fadeOn && !transport.cutting && (app.aiMain || transport.playing) ? app.fadeMs : 0
        maxHeight: desk.maxHeight
        maxFps: desk.maxFps
        cameraIds: app.cameraIds
        wantedIds: desk.allIds
    }
    // The picture sources on offer to the mixer (Switcher): the tracks shown
    // and the cameras taken in (on the board, not on the timeline).
    property var cameraIds: []
    Settings {
        id: sourceStore
        category: "sources"
        property string cameras: "[]"
        Component.onCompleted: {
            try {
                app.cameraIds = JSON.parse(cameras)
            } catch (e) {
                app.cameraIds = []
            }
            // Layouts kept from when there were two tracks: the one track's
            // layer is back if it waited aside, the others' are gone.
            Qt.callLater(() => {
                Switcher.bringBack("track:0")
                Switcher.rename({ "track:1": "", "track:2": "", "track:3": "" })
            })
        }
    }
    function setCameras(ids) {
        app.cameraIds = ids
        sourceStore.cameras = JSON.stringify(ids)
    }
    function addCamera(id) {
        if (app.cameraIds.indexOf(id) < 0)
            app.setCameras(app.cameraIds.concat([id]))
    }
    // A camera taken in that goes away (unplugged, the iPhone taken off)
    // leaves the board by itself once it has been missing for 10 seconds on
    // end: one that drops out of the list for a moment stays, its layer saying
    // 相机已断开 until it is back. One not yet seen this run may still be
    // waking, and is given a few seconds from the start before that.
    property var seenCameras: ({})
    property bool camerasSettled: false
    // Since when each camera taken in has been missing (Date.now()), by id.
    property var missingCameras: ({})
    Timer {
        interval: 6000
        running: !app.camerasSettled && app.cameraIds.length > 0
        onTriggered: {
            app.camerasSettled = true
            app.checkCameras()
        }
    }
    // Looked at again while one is missing: the list may not change again.
    Timer {
        interval: 1000
        repeat: true
        running: Object.keys(app.missingCameras).length > 0
        onTriggered: app.checkCameras()
    }
    function checkCameras() {
        const now = app.cameraIds.length ? Cameras.list.map(c => c.id) : []
        // An empty list may be the camera stack not answering: nothing goes on that.
        if (!now.length) {
            if (!app.cameraIds.length)
                app.missingCameras = ({})
            return
        }
        const seen = Object.assign({}, app.seenCameras)
        for (const id of now)
            seen[id] = true
        app.seenCameras = seen
        const at = Date.now()
        const missing = {}
        const gone = []
        for (const id of app.cameraIds) {
            if (now.indexOf(id) >= 0 || !(seen[id] || app.camerasSettled))
                continue
            const since = app.missingCameras[id] !== undefined ? app.missingCameras[id] : at
            if (at - since >= 10000)
                gone.push(id)
            else
                missing[id] = since
        }
        app.missingCameras = missing
        for (const id of gone)
            app.removeCamera("camera:" + id)
    }
    onCameraIdsChanged: Qt.callLater(app.checkCameras)
    Connections {
        target: app.cameraIds.length ? Cameras : null
        function onChanged() { app.checkCameras() }
    }
    function removeCamera(key) {
        app.setCameras(app.cameraIds.filter(c => "camera:" + c !== key))
        Switcher.rename({ [key]: "" })
    }
    // The timeline's one row.
    readonly property var trackRows: [{ key: "track:0", kind: "track", track: 0, name: "画面",
                                        entries: app.mainEntries, player: app }]
    // The mixer's sources: the track, then the cameras. Names only once
    // there are cameras: the list wakes the camera stack.
    readonly property var sources: {
        const list = app.trackRows.map(r => ({ id: r.key, name: r.name, empty: app.placedOn(r.track).length === 0 }))
        const cams = app.cameraIds.length ? Cameras.list : []
        const errors = projection.cameraErrors
        for (const id of app.cameraIds) {
            const c = cams.find(c => c.id === id)
            list.push({ id: "camera:" + id, name: c ? c.name : "相机（未连接）", error: errors[id] || "" })
        }
        return list
    }
    // A track emptied: what is on it goes back to the library. Not while
    // following runs (it is an edit).
    // A track's name pressed on the timeline: its layer chosen on the board.
    function pickSource(key) {
        mixer.selectSource(key)
    }
    function clearTrack(t) {
        if (!app.editable || !app.currentSet)
            return
        const placed = app.placedOn(t).map(e => e.id)
        if (placed.length)
            app.takeOffTrack(app.currentSet, placed)
    }
    // The track's own sound, in step with its picture (desk.hears: the sound
    // key on).
    AudioFollower {
        id: sound
        enabled: desk.hears
        source: app.shownEntry && !app.shownEntry.silent ? app.shownEntry.path : ""
        position: projection.position
        rate: projection.rate
        clockAtMs: projection.clockAtMs
        offsetMs: projection.offsetMs
        // Auto Loop: the sound turns back inside its own reading, unbroken.
        loopIn: transport.loopIn
        loopLength: !app.aiMain && transport.looping ? transport.loopLength : 0
        device: desk.soundDevice
        volume: desk.soundVolume
    }
    Settings {
        category: "player"
        property alias fadeMs: app.fadeMs
        property alias loop: app.loopOn
        property alias lowFrameRate: app.lowFrameRate
    }
    Shortcut {
        sequences: ["Left"]
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: app.keysLive && app.manualSeek && app.manualTempo && !!transport.entry
        onActivated: {
            Prefs.flash("nudge-1")
            app.nudge(-1)
        }
    }
    Shortcut {
        sequences: ["Right"]
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: app.keysLive && app.manualSeek && app.manualTempo && !!transport.entry
        onActivated: {
            Prefs.flash("nudge1")
            app.nudge(1)
        }
    }
    Shortcut {
        sequences: ["Up"]
        context: Qt.ApplicationShortcut
        enabled: app.keysLive && app.manualTempo
        onActivated: {
            app.nudgeTempo(0.01)
            Prefs.flash("speed")
        }
    }
    Shortcut {
        sequences: ["Down"]
        context: Qt.ApplicationShortcut
        enabled: app.keysLive && app.manualTempo
        onActivated: {
            app.nudgeTempo(-0.01)
            Prefs.flash("speed")
        }
    }
    // Effects: 1–8 (the number pad too) switch the effects in the rail's
    // right column, the faders' places, with Shift those in the left, the
    // knobs' (Live.layout); , and . tune the last one; their own switch in
    // the effects panel.
    readonly property bool effectKeysLive: Live.keysOn && !app.typing
    Instantiator {
        model: 8
        delegate: Shortcut {
            required property int index
            readonly property string digit: String(index + 1)
            sequences: [digit, "Num+" + digit]
            context: Qt.ApplicationShortcut
            autoRepeat: false
            enabled: app.effectKeysLive
            onActivated: Live.toggleEffect(Live.faderKey(index))
        }
    }
    Instantiator {
        model: 8
        delegate: Shortcut {
            required property int index
            // Shift and a digit come as the digit's shifted sign on some keyboards.
            sequences: ["Shift+" + (index + 1), "!@#$%^&*"[index]]
            context: Qt.ApplicationShortcut
            autoRepeat: false
            enabled: app.effectKeysLive
            onActivated: Live.toggleEffect(Live.knobKey(index))
        }
    }
    // Reactions: Q to P send the first ten in the rail (held, a stream).
    Instantiator {
        model: Live.reactionKeys.length
        delegate: Shortcut {
            required property int index
            sequence: Live.reactionKeys[index]
            context: Qt.ApplicationShortcut
            enabled: app.effectKeysLive && index < Live.reactions.length
            onActivated: {
                Live.react(Live.reactions[index].glyph)
                Live.reactionPressed(index)
            }
        }
    }
    Shortcut {
        sequences: [","]
        context: Qt.ApplicationShortcut
        enabled: app.effectKeysLive
        onActivated: Live.tune(-0.05)
    }
    Shortcut {
        sequences: ["."]
        context: Qt.ApplicationShortcut
        enabled: app.effectKeysLive
        onActivated: Live.tune(0.05)
    }
    Shortcut {
        sequences: ["Return", "Enter"]
        context: Qt.ApplicationShortcut
        enabled: app.keysLive && timeline.canJump
        onActivated: {
            Prefs.flash("jump")
            timeline.jump()
        }
    }
    Shortcut {
        sequences: ["-", "Num+-"]
        context: Qt.ApplicationShortcut
        enabled: app.keysLive
        onActivated: {
            Prefs.flash("zoomOut")
            timeline.zoomStep(1 / 1.3)
        }
    }
    Shortcut {
        sequences: ["=", "+", "Num++"]
        context: Qt.ApplicationShortcut
        enabled: app.keysLive
        onActivated: {
            Prefs.flash("zoomIn")
            timeline.zoomStep(1.3)
        }
    }
    // [ puts the track's picture over everything else on the air (its 快切 key).
    Shortcut {
        sequence: "["
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: app.keysLive
        onActivated: mixer.takeLive("track:0")
    }
    Shortcut {
        sequence: "\\"
        context: Qt.ApplicationShortcut
        enabled: app.keysLive
        onActivated: {
            Prefs.flash("fit")
            timeline.fit()
        }
    }

    // —— 素材: the videos and pictures used lately (AddPop, from the key at
    // the track's end), newest first, each with when it was last used (ms;
    // 0: not known, before this was kept); the library's videos after them ——
    property var recentKept: []
    property string recentJson: ""
    Settings {
        category: "library"
        property alias recent: app.recentKept
        property alias recentAt: app.recentJson
    }
    readonly property var recentAt: {
        try {
            const kept = JSON.parse(app.recentJson || "[]")
            if (Array.isArray(kept) && kept.length)
                return kept.filter(r => r && r.url)
        } catch (e) {}
        // As it was kept before: URLs alone.
        return (app.recentKept || []).map(u => ({ url: String(u), at: 0 }))
    }
    // { url, at } newest first: those used, then the library's others.
    readonly property var recentItems: {
        const out = []
        const seen = {}
        const add = (u, at) => {
            u = String(u)
            if (u && !seen[u]) {
                seen[u] = true
                out.push({ url: u, at: at || 0 })
            }
        }
        for (const r of app.recentAt)
            add(r.url, r.at)
        for (let i = app.entries.length - 1; i >= 0; --i)
            add(Engine.fileUrl(app.entries[i].path), 0)
        return out.slice(0, 400)
    }
    readonly property var recentUrls: recentItems.map(r => r.url)
    function keepRecent(list) {
        app.recentJson = JSON.stringify(list.slice(0, 200))
    }
    function noteRecent(urls) {
        const fresh = Array.prototype.slice.call(urls || []).map(u => String(u))
        if (!fresh.length)
            return
        const now = Date.now()
        app.keepRecent(fresh.map(u => ({ url: u, at: now }))
                       .concat(app.recentAt.filter(r => fresh.indexOf(r.url) < 0)))
    }
    // Off the list (从列表移除): forgotten here, and a video only in the
    // library (on no track) leaves it too. What is on the timeline stays;
    // the files are never touched.
    function forgetRecent(urls) {
        const gone = Array.prototype.slice.call(urls || []).map(u => String(u))
        if (!gone.length)
            return
        app.keepRecent(app.recentAt.filter(r => gone.indexOf(r.url) < 0))
        if (!app.editable)
            return
        for (const set of app.sets) {
            for (const e of set.entries) {
                if (e.enabled === false && gone.indexOf(String(Engine.fileUrl(e.path))) >= 0)
                    Engine.removeEntry(set.id, e.id)
            }
        }
    }
    Shortcut {
        sequence: "Ctrl+B"
        context: Qt.ApplicationShortcut
        onActivated: {
            Prefs.flash("add")
            app.openAdd(timeline.addKey)
        }
    }
    // 素材 from the window's lower right corner, over the timeline's keys
    // (never on them); a second press on its key puts it away. Sized by the
    // window: four fifths of its width, never wider than six tiles a row,
    // and four fifths of the room above the timeline (one part left empty
    // to four).
    function openAdd(key) {
        if (addPop.visible) {
            addPop.close()
            return
        }
        addPop.parent = key
        app.placeAdd()
        addPop.open()
    }
    function placeAdd() {
        const key = addPop.parent
        if (!key || !key.mapToItem)
            return
        const at = key.mapToItem(app.contentItem, 0, 0)
        const foot = timeline.mapToItem(app.contentItem, 0, 0).y - 6
        const room = Math.max(0, foot - Math.max(app.barMargin, app.titleHeight))
        addPop.width = Math.min(addPop.widest, Math.max(Math.min(560, app.width - 16), Math.round(app.width * 0.8)))
        addPop.height = Math.max(Math.min(320, room), Math.round(room * 0.8))
        addPop.x = Math.round(app.width - app.barMargin - addPop.width - at.x)
        addPop.y = Math.round(foot - addPop.height - at.y)
    }
    // (Kept so as the window or the timeline is sized: see onWidthChanged.)

    // —— Every video placed on the timeline is analysed; with 自动分析 on (素材's
    // analysis line; off at first) every other video on 素材's list too, after
    // them (Engine.analyse passes over those analysed already, whose caches
    // are used as they are; how many at once is the engine's, fewer while
    // following). One taken off the timeline and the list (or, 自动分析 off,
    // off the timeline) stops being analysed. Following meanwhile goes on as
    // it was and takes a video in once it is analysed (the engine). ——
    property bool autoAnalysisOn: false
    Settings {
        category: "analysis"
        property alias auto: app.autoAnalysisOn
    }
    onAutoAnalysisOnChanged: autoAnalyse.restart()
    // The videos analysed, in turn: those placed, then (自动分析) the list's.
    readonly property var analysisUrls: {
        const placed = app.placedUrls
        if (!app.autoAnalysisOn)
            return placed
        const listed = app.recentUrls.filter(u => /\.(mp4|m4v|mkv|mov|webm)$/i.test(u) && placed.indexOf(u) < 0)
        return placed.concat(listed)
    }
    readonly property var placedUrls: {
        const out = []
        for (const e of app.entries) {
            if (e.enabled === false || e.silent)
                continue
            const u = String(Engine.fileUrl(e.path))
            if (out.indexOf(u) < 0)
                out.push(u)
        }
        return out
    }
    onAnalysisUrlsChanged: autoAnalyse.restart()
    Timer {
        id: autoAnalyse
        interval: 400
        onTriggered: {
            const wanted = app.analysisUrls
            const a = Engine.analysis || {}
            const busy = (a.files || []).map(f => f.path).concat(a.queued || [])
            const gone = busy.map(p => String(Engine.fileUrl(p))).filter(u => wanted.indexOf(u) < 0)
            if (gone.length)
                Engine.dropAnalysis(gone)
            const todo = wanted.filter(u => !(Engine.analysedRevision >= 0 && Engine.isAnalysed(u)))
            if (todo.length)
                Engine.analyse(todo)
        }
    }
    // What isAnalysed() answers comes a moment later: asked again then.
    Connections {
        target: Engine
        function onAnalysedChanged() {
            if (!Engine.analysis.running)
                autoAnalyse.restart()
        }
    }

    // Light or dark for what the system draws too (dialogs, menus, the
    // window's keys), where it allows that.
    function applyScheme() {
        try {
            Qt.styleHints.colorScheme = Theme.dark ? Qt.ColorScheme.Dark : Qt.ColorScheme.Light
        } catch (e) {
        }
    }
    Connections {
        target: Theme
        function onDarkChanged() { app.applyScheme() }
    }

    // —— The picture over the timeline: the picture takes what the
    // timeline (fixed at the foot) leaves ——
    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Item {
            id: canvas
            Layout.fillWidth: true
            Layout.fillHeight: true
            readonly property real aspect: Math.max(0.2, desk.aspect)

            // —— The board: the picture as the audience will see it and
            // where it is made, against the window's edges ——
            Composer {
                id: mixer
                anchors.fill: parent
                sources: app.sources
                textures: desk.textures
                aspect: desk.aspect
                entry: projection.entry
                output: desk
                cameraIds: app.cameraIds
                keysHost: timeline.keysHost
                zoomHost: topBar.zoomSlot
                onAddCamera: id => app.addCamera(id)
                onRemoveCamera: key => app.removeCamera(key)
            }

            // The output and the sources' light copies; it takes no room.
            Desk {
                id: desk
                lowFps: app.lowFrameRate
                source: projection.surface
                entry: projection.entry
                projection: projection
                sound: sound
                sourceIds: app.sources.map(s => s.id)
                monitorWidth: mixer.pictureWidth
            }
        }

        // —— The timeline at the foot: one line of keys over the track;
        // its top edge sizes it (a double-click gives the size back) ——
        Timeline {
            id: timeline
            objectName: "timeline"
            Layout.fillWidth: true
            Layout.preferredHeight: app.footH
            addOut: addPop.visible
            onAddMedia: key => app.openAdd(key)
            tracks: app.trackRows
            textures: desk.textures
            followTrack: app.followTrack
            onPickSource: key => app.pickSource(key)
            onClearTrack: track => app.clearTrack(track)
            onTakeLive: key => mixer.takeLive(key)
            onBringUp: key => mixer.bringUp(key)
            keysInset: 0
            // Done once the drop is over: the rows are made anew by it.
            onDropEntries: (ids, track, append) => Qt.callLater(append ? app.placeOn : app.replaceOn, ids, track)
            onDropFiles: (urls, track, append) => Qt.callLater(app.dropFilesOn, urls, track, append)
            onRemoveEntry: id => Qt.callLater(app.takeOff, id)
            setId: app.currentSet ? app.currentSet.id : ""
            setName: app.currentSet ? app.currentSet.name : ""
            running: app.running
            phase: app.phase
            player: app
            FollowStrip {
                id: strip
                app: app
                barHost: timeline.followHost
            }
            MouseArea {
                z: 100
                width: parent.width
                height: 5
                hoverEnabled: true
                preventStealing: true
                // Not over a preview box standing on the track (光标, 听到):
                // there the press is the box's, and the height stays.
                property bool covered: false
                function coveredAt(m) {
                    const p = mapToItem(null, m.x, m.y)
                    return timeline.coversAt(p.x, p.y)
                }
                cursorShape: covered ? Qt.ArrowCursor : Qt.SizeVerCursor
                property real from: 0
                property real base: 0
                onPressed: m => {
                    if (coveredAt(m)) {
                        m.accepted = false
                        return
                    }
                    from = mapToGlobal(m.x, m.y).y
                    base = app.footH
                }
                onPositionChanged: m => {
                    if (pressed)
                        app.bottomHeight = Math.round(base - (mapToGlobal(m.x, m.y).y - from))
                    else
                        covered = coveredAt(m)
                }
                onExited: covered = false
                onDoubleClicked: m => {
                    if (!coveredAt(m))
                        app.bottomHeight = 0
                }
            }
        }
    }

    // —— Over the picture: 素材 (AddPop, from the board's ＋, also ⌘B); the
    // effects and the reactions are on the board (Composer) ——
    readonly property real barMargin: 8
    readonly property real footH: Math.max(timeline.leastHeight, Math.min(app.height * 0.5, app.bottomHeight))
    AddPop {
        id: addPop
        app: app
        composer: mixer
    }
    // At the top: the top bar, out while the pointer is at the window's
    // top edge (on macOS in the title bar's row, beside the window's own
    // buttons, which come out with it). Dark blue.
    Reveal {
        id: topReveal
        edge: "top"
        holding: topBar.holding
        pinned: Prefs.topBarPinned
        width: app.width
        height: topBar.implicitHeight
        TopBar {
            id: topBar
            anchors.fill: parent
            inset: app.visibility === Window.FullScreen ? 0 : app.titleInset
            titleHeight: app.visibility === Window.FullScreen ? 0 : app.titleHeight
            // Projecting or not is told by the output key (red while it projects).
            status: app.running ? app.phaseText(app.phase) : ""
        }
    }

    // A bar over the picture at one edge of the window: out while the
    // pointer is at that edge, or over the bar once it is out, or while it
    // is `holding` or `pinned`; away a moment after none of that holds.
    component Reveal: Item {
        id: rv
        property string edge: "bottom"
        // Out when the pointer reaches its edge (else only pinned or holding).
        property bool atEdge: true
        property bool holding: false
        property bool pinned: false
        property bool shown: false
        function wanted() {
            if (pinned || holding || app.barsForced)
                return true
            if (!app.pointerIn || !atEdge)
                return false
            const p = app.pointer
            // The top bar comes out anywhere in the row it takes (on macOS the
            // title bar's), not only at the very edge.
            const reach = edge === "top" ? Math.max(10, height) : 10
            if (edge === "top" ? p.y < reach : edge === "bottom" ? p.y > app.height - reach
                    : edge === "left" ? p.x < reach : p.x > app.width - reach)
                return true
            const m = 24
            return shown && p.x >= x - m && p.x <= x + width + m && p.y >= y - m && p.y <= y + height + m
        }
        function update() {
            if (wanted()) {
                hideLater.stop()
                shown = true
            } else if (shown && !hideLater.running) {
                hideLater.restart()
            }
        }
        onHoldingChanged: update()
        onPinnedChanged: update()
        Timer {
            id: hideLater
            interval: 500
            onTriggered: if (!rv.wanted()) rv.shown = false
        }
        z: 800
        opacity: shown ? 1 : 0
        visible: opacity > 0
        enabled: shown
        Behavior on opacity { NumberAnimation { duration: Theme.quick } }
    }
    // A bar's ground: rounded, its edge drawn (it floats over the picture).
    component Panel: Rectangle {
        anchors.fill: parent
        radius: Theme.radiusLg
        color: Theme.bg
        border.width: 1
        border.color: Theme.line
    }

    // Laid out at start: as large as the screen allows, the picture's shape
    // over the timeline.
    function fitToScreen() {
        const r = WindowGroup.available(app)
        const a = canvas.aspect
        const top = app.titleHeight > 0 ? 0 : 32
        const w = Math.max(app.minimumWidth, Math.min(r.width, (r.height - top - app.footH) * a))
        app.width = Math.round(w)
        app.height = Math.round(w / a + app.footH)
        app.x = Math.round(r.x + (r.width - w) / 2)
        app.y = Math.round(r.y + top)
    }
    // In a window (not full screen) the picture keeps its shape: the
    // window is the picture's width by the picture's height and the
    // timeline. Its width sized, its height follows; its height sized, its
    // width does; the timeline sized, the width gives way. Kept within the
    // screen. Full screen, the picture fits and black fills the rest.
    property bool shaping: false
    function shapeTo(byWidth) {
        if (shaping || app.visibility === Window.FullScreen || app.visibility === Window.Minimized
                || app.visibility === Window.Hidden)
            return
        const a = canvas.aspect
        const f = app.footH
        let w = app.width
        let h = app.height
        if (byWidth)
            h = Math.round(w / a + f)
        else
            w = Math.round((h - f) * a)
        const r = WindowGroup.available(app)
        if (h > r.height) {
            h = Math.floor(r.height)
            w = Math.round((h - f) * a)
        }
        if (w > r.width) {
            w = Math.floor(r.width)
            h = Math.round(w / a + f)
        }
        if (w === app.width && h === app.height)
            return
        shaping = true
        app.width = w
        app.height = h
        shaping = false
    }
    onWidthChanged: {
        shapeTo(true)
        if (addPop.visible)
            Qt.callLater(app.placeAdd)
    }
    onHeightChanged: {
        shapeTo(false)
        if (addPop.visible)
            Qt.callLater(app.placeAdd)
    }
    onFootHChanged: {
        shapeTo(false)
        if (addPop.visible)
            Qt.callLater(app.placeAdd)
    }
    Connections {
        target: desk
        function onAspectChanged() { app.shapeTo(true) }
    }
    onWindowKeysShownChanged: Qt.callLater(() => WindowGroup.showKeys(app, app.windowKeysShown))

    // Files dragged from the left (Library): this stand-in follows the
    // pointer over the window and carries the drag (internal, keys
    // "kvj-entry") to the track rows and the board. It lives here, not
    // in the file's row, which may be made anew while the drag still runs.
    property bool draggingEntries: false
    function entryDragBegin(ids, title, at) {
        entryGhost.entryIds = ids
        entryGhost.fileUrls = []
        entryGhost.title = title
        app.entryDragMove(at)
        app.draggingEntries = true
    }
    // Files dragged from the left (Library): the same stand-in carries their URLs.
    function fileDragBegin(urls, title, at) {
        entryGhost.entryIds = []
        entryGhost.fileUrls = urls
        entryGhost.title = title
        app.entryDragMove(at)
        app.draggingEntries = true
    }
    function entryDragMove(at) {
        entryGhost.x = at.x - entryGhost.width / 2
        entryGhost.y = at.y - entryGhost.height / 2
        app.pointer = at
        app.pointerIn = true
        app.updateBars()
    }
    function entryDragEnd(drop) {
        if (!app.draggingEntries)
            return
        if (drop)
            entryGhost.Drag.drop()
        else
            entryGhost.Drag.cancel()
        app.draggingEntries = false
    }
    // The drawer's list is made anew whenever an entry changes, the row a
    // drag began on with it: the pointer is followed and let go here, over
    // the whole window (a passive watch that takes nothing from anyone).
    Item {
        parent: app.contentItem
        anchors.fill: parent
        z: 999
        PointHandler {
            acceptedButtons: Qt.LeftButton
            onPointChanged: if (active && app.draggingEntries) app.entryDragMove(point.scenePosition)
            onActiveChanged: if (!active && app.draggingEntries) app.entryDragEnd(true)
        }
        // Where the pointer is, for the bars over the picture (it only watches).
        HoverHandler {
            id: edgeHover
            onPointChanged: {
                app.pointer = point.position
                app.pointerIn = hovered
                app.updateBars()
            }
            onHoveredChanged: {
                app.pointerIn = hovered
                app.updateBars()
            }
        }
    }

    Rectangle {
        id: entryGhost
        property var entryIds: []
        property var fileUrls: []
        property string title: ""
        parent: app.contentItem
        z: 1000
        visible: app.draggingEntries
        width: Math.min(260, ghostText.implicitWidth + 24)
        height: 30
        radius: Theme.radius
        color: Theme.raised
        border.width: 1
        border.color: Theme.line
        opacity: 0.92
        Drag.active: app.draggingEntries
        Drag.dragType: Drag.Internal
        Drag.keys: ["kvj-entry"]
        Drag.hotSpot.x: width / 2
        Drag.hotSpot.y: height / 2
        Text {
            id: ghostText
            anchors.centerIn: parent
            width: Math.min(implicitWidth, 236)
            text: entryGhost.title
            font.pixelSize: Theme.sizeSm
            font.weight: Font.Medium
            color: Theme.text
            elide: Text.ElideRight
        }
    }

    // `--add <file or folder>` adds it at start, the same way the add keys do.
    Component.onCompleted: {
        Qt.callLater(app.noteShown)
        Qt.callLater(app.fitToScreen)
        const args = Qt.application.arguments
        for (let i = 0; i + 1 < args.length; ++i)
            if (args[i] === "--add")
                app.addUrls([Engine.fileUrl(args[i + 1])])
        app.cue()
        app.applyScheme()
        app.oneLibrary()
    }

    // Closing the window (its key, Cmd+W, Alt+F4) or quitting (Cmd+Q, the
    // Dock's 退出) is always asked first: a key hit by mistake must not end a
    // show, and during one it would stop following and take the picture away.
    // Not asked: an update restarting KVJ, or the computer logging out,
    // restarting or shutting down (Engine.quitUnasked), which a question
    // would hold up or cancel.
    property bool quitting: false
    // How the window was last shown (maximised, full screen…), to bring it back
    // as it was when minimised.
    property int shownAs: Window.Windowed
    onVisibilityChanged: {
        if (app.visibility === Window.Windowed || app.visibility === Window.Maximized)
            Qt.callLater(app.shapeTo, true)
        if (app.visibility !== Window.Minimized && app.visibility !== Window.Hidden)
            app.shownAs = app.visibility
    }
    MessageDialog {
        id: quitDialog
        title: "退出 SyncVJ Player？"
        text: projection.visible ? "投屏正在进行，退出会收起投屏画面" + (app.running ? "并停止跟随。" : "。")
            : app.running ? "跟随正在进行，退出会停止它。"
            : "确定要退出 SyncVJ Player 吗？"
        buttons: MessageDialog.Ok | MessageDialog.Cancel
        onAccepted: {
            app.quitting = true
            Qt.quit()
        }
    }
    // The projection's own close (its key, Alt+F4 while it has the focus) is
    // asked here, on the operator's screen, never on the audience's.
    MessageDialog {
        id: hideDialog
        title: "收起投屏？"
        text: "投屏画面会从屏幕上收起。"
        buttons: MessageDialog.Ok | MessageDialog.Cancel
        onAccepted: projection.closeOutput()
    }
    Connections {
        target: projection
        function onCloseAsked() { hideDialog.open() }
    }
    onClosing: close => {
        if (!app.quitting && app.visible && !Engine.quitUnasked()) {
            close.accepted = false
            // The question is seen, the window minimised or behind others too.
            if (app.visibility === Window.Minimized)
                app.visibility = app.shownAs
            app.raise()
            app.requestActivate()
            quitDialog.open()
            return
        }
        app.quitting = true
        if (app.running)
            Engine.stop()
        projection.closeOutput()
    }
}
