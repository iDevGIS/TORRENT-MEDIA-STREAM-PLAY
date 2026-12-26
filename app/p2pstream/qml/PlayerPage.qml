import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Window
import P2PStream.Video

Item {
    id: player
    objectName: "player"
    property var appWindow
    // the keys are the player's only while it is in front (not under the Peers page: Main.peersOpen)
    readonly property bool keysOn: !(appWindow && (appWindow.peersOpen || appWindow.playlistsOpen)) && !liveOverlay.typing && !mini

    // Dev aid for screenshots (P2PSTREAM_DEV_SHOW): open one menu or the info panel.
    function devShow(what) {
        controlsShown = true
        if (what.indexOf(",") > 0) { for (const w of what.split(",")) devShow(w); return }
        if (what === "hdr") { backend.hdrOutput = !backend.hdrOutput; return }     // switch HDR mode while playing
        if (what === "full") { toggleFull(); return }
        // the seek bar's picture, as if the mouse pointed there ("film:0.2" = a fifth of the way along)
        if (what === "film" || what.indexOf("film:") === 0) { seek.devHover = parseFloat(what.slice(5)) || 0.62; return }
        if (what === "pip") { togglePip(); return }
        if (what === "mini") { leave(); return }             // on to the library while it plays: the mini player
        if (what === "cast") { openCast(); return }
        if (what === "episodes") { openEpisodes(); return }
        if (what === "queue") { queueOpen = true; return }            // the playing playlist's panel
        if (what === "upnext") { upNext.start(); return }
        if (what.startsWith("castTo:")) { startCast(what.slice(7)); return }
        if (what.startsWith("track:")) {      // track:<no>: the Tracks panel with that track's details open
            tracksOpen = true
            const e = episodeList.find((x) => x.no === Number(what.slice(6)))
            if (e) trackPanel.openFile = e.index
            return
        }
        if (what.startsWith("effects")) {      // effects:sound|picture|space (space = sound, scrolled to the sound space)
            const tab = what.slice(8) || "sound"
            openEffects(tab === "space" ? "sound" : tab)
            if (tab === "space") Qt.callLater(effectsPanel.toEnd)
            return
        }
        if (what === "subs") player.openMenu(subMenu, subBtn)
        else if (what === "audio") player.openMenu(audioMenu, audioBtn)
        else if (what === "speed") player.openMenu(speedMenu, speedBtn)
        else if (what === "more") moreMenu.popup(moreBtn, 0, -moreMenu.implicitHeight - 8)
        else if (what === "picture") openPicture()
        else if (what === "info") drawer = true
        else if (what === "video") videoPanel = true
    }
    readonly property bool full: appWindow && appWindow.visibility === Window.FullScreen
    readonly property bool pip: !!(appWindow && appWindow.pipMode)     // picture in picture (Main.enterPip)
    // Mini player (Main.miniPlayer): "My videos" while something plays keeps it playing; this page stays loaded and
    // Main shrinks it onto the sidebar's Now playing card. Like picture in picture, only the stage is left of it.
    readonly property bool mini: !!(appWindow && appWindow.miniPlayer)
    readonly property bool bare: pip || mini
    property string nowTitle: ""        // what plays, for the Now playing card (mediaTick)
    property string nowArtist: ""
    function goMini() {
        if (full) appWindow.showNormal()
        backend.savePosition(player.pos, player.dur)
        appWindow.miniFor = backend.lessonId
        appWindow.miniPlayer = true
    }
    function togglePip() {
        if (!appWindow) return
        if (pip) { appWindow.leavePip(); return }
        const i = video.pictureInfo()
        appWindow.enterPip(i.videoW && i.videoH ? i.videoW / i.videoH : 16 / 9)
    }
    property bool drawer: false
    property bool videoPanel: false     // the Video info panel (V)
    // Live (TMSP Deck): the host watches here as usual and the room follows this player, like a live stream
    readonly property bool liveHere: !!deck.live.on && deck.live.id === backend.lessonId
    // how far above the foot of the stage the subtitles reach, in px (0 = no subtitle is on): they stand about 4 %
    // above the foot, plus the style's lift and subRaise, and are taken as two lines of mpv's 38/720 size
    readonly property real subTop: (video.tracks || []).some((t) => t.type === "sub" && t.selected) && video.height > 0
        ? video.height * ((4 + (video.subStyle.lift || 0) + video.subRaise) / 100
                          + 2 * 38 * 1.3 / 720 * (video.subStyle.size || 1)) : 0
    property bool liveOpen: false       // the Live panel (LivePanel.qml) in the drawer slot
    property bool leaveAfterEnd: false  // Back while live asked to end it: leave once it has ended
    onLiveOpenChanged: if (liveOpen) { drawer = false; tracksOpen = false; effectsOpen = false; queueOpen = false }
    function liveFollow() { if (liveHere && !casting) deck.liveFollow(video.position, video.paused) }
    // the host's sound track and subtitle (and its style) go to the room: phones hear and see what the host does
    function liveTracks() {
        if (!liveHere) return
        const ts = video.tracks || []
        const a = ts.find((t) => t.type === "audio" && t.selected)
        const s = ts.find((t) => t.type === "sub" && t.selected)
        // a picture subtitle (PGS, VobSub) is burned into the room's picture; a text one goes to each phone as text
        const image = !!s && (["hdmv_pgs_subtitle", "dvd_subtitle", "dvb_subtitle", "xsub"].indexOf(s.codec) >= 0
                              || /\.(sup|idx|sub)$/i.test(s.file || ""))
        deck.liveTracks({ aid: a ? a.id : 0, sid: s && !s.external ? s.id : 0, file: s && s.external ? s.file : "",
                          subs: ts.filter((t) => t.type === "sub" && !t.external).length, image: image,
                          style: video.subStyle,
                          viz: video.musicOnly ? backend.visualizer : "" })    // a song's picture in the room looks like the host's
    }
    onLiveHereChanged: if (liveHere) Qt.callLater(liveTracks)
    Timer { interval: 1000; repeat: true; running: player.liveHere; onTriggered: player.liveFollow() }
    Connections {
        target: video
        enabled: player.liveHere
        function onPausedChanged() { player.liveFollow() }
        function onTracksChanged() { player.liveTracks() }
        function onSubStyleChanged() { player.liveTracks() }
        function onVideoInfoChanged() { player.liveTracks() }      // musicOnly is known: a song's look goes too
    }
    Connections {
        target: backend
        enabled: player.liveHere && video.musicOnly
        function onSettingsChanged() { player.liveTracks() }      // another visualizer picked: the room's picture follows
    }
    Connections {
        target: deck
        function onLiveEnded(summary) { if (player.leaveAfterEnd) player.quit(true) }
    }
    property bool controlsShown: true
    // how far subtitles move up while the fullscreen controls float over the picture (% of the height; they stand
    // about 3 % above the foot by themselves). Declared here, not on the MpvVideo: a QML property added to that
    // item left HDR mode's picture black in fullscreen
    readonly property real barRaise: full && controlsShown && !bare && video.height > 0
        ? Math.max(0, Math.ceil((controls.height + 24 + 12) / video.height * 100 - 3)) : 0
    readonly property var cur: backend.current
    readonly property bool ready: backend.phase === "ready"
    // pictures along the seek bar (SeekBar.film): asked when a file is ready, and again now and then while it
    // has none (a video still downloading gets them once it is whole); never for music or a cast
    property string filmSource: ""
    readonly property bool filmMay: ready && !album && !casting && !bare
    function askFilm() { filmSource = filmMay ? backend.filmStrip() : "" }
    onFilmMayChanged: askFilm()
    Connections { target: backend; function onPlayerChanged() { if (player.filmSource !== "" || !player.ready) player.askFilm() } }
    Timer { interval: 20000; repeat: true; running: player.filmMay && player.filmSource === ""; onTriggered: player.askFilm() }
    // menus over the video: in HDR mode they need windows of their own to show above the native video
    readonly property int popupKind: video.nativeActive ? Popup.Window : Popup.Item

    function saveAndStop() {
        if (casting) { const p = caster.stop(); if (p > 1) video.seekTo(p) }
        if (video.position > 3) backend.captureThumb(video, true)
        backend.savePosition(player.pos, player.dur)
        video.paused = true
    }
    // "My videos", the sidebar, Back: on to the library. While it plays it plays on, small (goMini); else quit()
    function leave(force) {
        if (force !== true && ready && !casting && !isPaused && !pip && !mini) goMini()
        else quit(force)
    }
    function quit(force) {
        if (mini) appWindow.miniPlayer = false
        if (liveHere && force !== true) {     // leaving the player ends the live room: ask first (in the Live panel)
            if (full) appWindow.showNormal()
            if (pip) appWindow.leavePip()
            liveOpen = true
            livePanel.asking = true
            leaveAfterEnd = true
            return
        }
        if (full) appWindow.showNormal()
        const p = player.pos, d = player.dur
        if (casting) caster.stop()
        // the card shows where you stopped (a dark frame is skipped and the old one kept)
        if (video.position > 3) backend.captureThumb(video, true)
        // Stop mpv for good before the page goes: otherwise it kept playing (sound and all) with no controls left.
        // release(): silent now, mpv's core closes on a worker thread (shutdown() here froze the app for ~1 s)
        video.release()
        if (media) media.hide()
        if (aiCtl) aiCtl.gone()
        backend.leavePlayer(p, d)
    }
    Component.onDestruction: {      // any other way out: at least the sound stops
        video.stop()
        if (media) media.hide()
        if (aiCtl) aiCtl.gone()
    }

    // ---- Windows media controls (smtc.py): the flyout and the media keys show and drive what plays here
    readonly property var media: typeof mediaControls !== "undefined" ? mediaControls : null
    property string mediaKey: ""
    property string nowCover: ""        // the playing track's cover (or the video's card picture): the Ring shows it
    function mediaTick() {
        if (!ready) return
        let title = cur.title || cur.name || "", artist = series ? episodeLabel() : "", albumName = "", cover = cur.thumb || ""
        if (album) {
            const e = (tracksOpen ? episodeList : backend.episodes(backend.lessonId)).find((x) => x.current) || {}
            title = e.title || e.name || title
            artist = e.artist || ""
            albumName = cur.title || cur.name || ""
            cover = e.cover || ""
        }
        nowCover = cover
        nowTitle = title
        nowArtist = artist || albumName
        if (aiCtl) aiCtl.report(title, artist, albumName, isPaused, pos, dur, Math.round(video.volume), canNext, canPrev,
                                     casting ? (caster.state === "connecting" ? "loading" : caster.state) : video.playState,
                                     casting ? "" : video.playError)
        if (!media) return
        const key = [title, artist, albumName, cover, album, canNext, canPrev].join("
")
        if (key !== mediaKey) {
            mediaKey = key
            media.show(title, artist, albumName, cover, album, canNext, canPrev)
        }
        media.setState(!isPaused, pos, dur)
    }
    Timer { interval: 1000; repeat: true; running: player.ready; triggeredOnStart: true; onTriggered: player.mediaTick() }
    onIsPausedChanged: mediaTick()
    Connections {
        target: player.media
        function onPlayRequested() { if (player.isPaused) player.togglePlay() }
        function onPauseRequested() { if (!player.isPaused) player.togglePlay() }
        function onToggleRequested() { player.togglePlay() }
        function onStopRequested() { if (!player.isPaused) player.togglePlay() }
        function onNextRequested() { if (player.canNext) player.step(1) }
        function onPreviousRequested() {        // like every player: back to the start first, then the one before
            if (player.pos > 3 || !player.canPrev) player.seekTo(0)
            else player.step(-1)
        }
        function onSeekRequested(s) { player.seekTo(s) }
    }

    // ---- AI control (aibridge.py): an assistant's tools drive the player as the media keys do
    readonly property var aiCtl: typeof ai !== "undefined" ? ai : null
    Connections {
        target: player.aiCtl
        function onPlayAsked() {        // set, not toggled: isPaused can be a moment old
            if (player.casting) { if (player.isPaused) player.togglePlay() }
            else if (player.isPaused) video.paused = false
        }
        function onPauseAsked() { if (!player.isPaused) player.togglePlay() }
        function onSeekAsked(s) { player.seekTo(s) }
        function onStepAsked(by) {
            if (by > 0) { if (player.canNext) player.step(1) }
            else if (player.pos > 3 || !player.canPrev) player.seekTo(0)
            else player.step(-1)
        }
        function onVolumeAsked(n) { video.volume = n; if (video.muted) video.muted = false }
        function onEpisodeAsked(index) { player.playEpisode(index) }
        function onStopAsked() { player.quit() }
    }

    // ---- episodes: a torrent with several videos (a series, a course)
    readonly property bool series: (cur.episodes || 0) > 1
    // an album: the "episodes" are its tracks (streamer.video_files), and the next one starts right away
    readonly property bool album: video.musicOnly
    function episodeLabel() {
        return !series ? "" : album ? qsTr("Track %1 of %2").arg(cur.episodeNo).arg(cur.episodes)
                                    : qsTr("Episode %1 of %2").arg(cur.episodeNo).arg(cur.episodes)
    }
    function playEpisode(index) {
        if (index < 0) return
        upNext.cancel()
        episodesPopup.close()
        if (casting) caster.stop()
        if (video.position > 3) backend.captureThumb(video, true)
        player.thumbTaken = false
        backend.playEpisode(backend.lessonId, index, player.pos, player.dur)
    }
    property var episodeList: []
    onEpisodeListChanged: episodeRows.sync(episodeList, "index")
    KeptModel { id: episodeRows }
    function openEpisodes() {
        episodeList = backend.episodes(backend.lessonId)
        if (!full) {          // the Tracks / Episodes panel on the right (TrackPanel.qml); in fullscreen, the popup
            tracksOpen = !tracksOpen
            if (tracksOpen) drawer = false
        } else episodesPopup.open()
    }
    property bool tracksOpen: false
    onDrawerChanged: if (drawer) { tracksOpen = false; effectsOpen = false; liveOpen = false; queueOpen = false }
    onTracksOpenChanged: if (tracksOpen) { effectsOpen = false; liveOpen = false; queueOpen = false; episodeList = backend.episodes(backend.lessonId) }
    // a playlist plays (backend.queue): Next / Previous and the end of a file step through it, not through the
    // video's own episodes, and its items show in the drawer slot (QueuePanel.qml)
    readonly property var queue: backend.queue
    readonly property bool queued: (queue.count || 0) > 0
    property bool queueOpen: false
    onQueueOpenChanged: if (queueOpen) { drawer = false; tracksOpen = false; effectsOpen = false; liveOpen = false }
    onQueuedChanged: { if (!queued) queueOpen = false; else if (width >= 1100 && !drawer && !full && !bare) queueOpen = true }
    Component.onCompleted: if (queued && width >= 1100 && !full && !bare) queueOpen = true
    readonly property var mpvItem: video         // the mini player's card draws the sound from it (MiniSpectrum)
    readonly property bool canNext: queued ? !!queue.next : (cur.nextEpisode ?? -1) >= 0
    readonly property bool canPrev: queued ? !!queue.prev : (cur.prevEpisode ?? -1) >= 0
    function step(by) {
        if (!queued) { playEpisode(by > 0 ? (cur.nextEpisode ?? -1) : (cur.prevEpisode ?? -1)); return }
        upNext.cancel()
        episodesPopup.close()
        if (casting) caster.stop()
        if (video.position > 3) backend.captureThumb(video, true)
        player.thumbTaken = false
        backend.queueStep(by, player.pos, player.dur)
    }
    function queuePick(at) {
        upNext.cancel()
        if (casting) caster.stop()
        if (video.position > 3) backend.captureThumb(video, true)
        player.thumbTaken = false
        backend.savePosition(player.pos, player.dur)
        backend.queueJump(at)
    }
    // Crossfade: a song of a playlist into the next song (crossfade.py). The file must be all on this PC (the tail
    // of the old song is read from disk); not for Repeat one or while casting. With a live room the room mixes the
    // two itself (deck.liveFade; into another album too: Main's onQueueMoved takes the room along). A few seconds
    // before the fade the tail is opened; at the fade the list steps on.
    property bool fadeReady: false
    readonly property int fadeSecs: backend.crossfade
    readonly property bool canFade: queued && album && fadeSecs > 0 && !casting && !isPaused && !!queue.next && !!queue.nextMusic
                                    && backend.queueRepeat !== "one" && (!deck.live.on || liveHere)
                                    && dur > fadeSecs * 3
    function fadeTick() {
        const left = dur - pos
        if (!canFade || left > fadeSecs + 4) {
            if (fadeReady) { fadeReady = false; video.crossfadeCancel() }
            return
        }
        if (!fadeReady) {
            if (left > fadeSecs + 0.5) fadeReady = video.crossfadePrepare(backend.queueFilePath(), fadeSecs)
        } else if (left <= fadeSecs) {
            fadeReady = false
            const from = backend.queueFilePath(), was = dur
            if (video.crossfadeGo(fadeSecs)) {
                if (liveHere) deck.liveFade(from, was, fadeSecs)     // the room fades the two songs into each other too
                step(1)
            }
        }
    }
    onPosChanged: if (queued) fadeTick()
    Connections {
        target: backend
        function onQueueReplay() { video.seekTo(0); if (video.paused) video.togglePause() }    // the same file again
    }
    // the Effects panel (EffectsPanel.qml): equalizer and picture adjustments, in the same right-hand slot
    property bool effectsOpen: false
    onEffectsOpenChanged: if (effectsOpen) { drawer = false; tracksOpen = false; liveOpen = false; queueOpen = false }
    function openEffects(tab) {
        if (effectsOpen && effectsPanel.tab === tab) { effectsOpen = false; return }
        effectsPanel.tab = tab
        effectsOpen = true
    }
    // an album opens with its tracks in view when the window has room for them
    property string albumShown: ""
    function showAlbum() {
        if (!album || !series || albumShown === backend.lessonId) return
        albumShown = backend.lessonId
        episodeList = backend.episodes(backend.lessonId)
        if (width >= 1100 && !drawer && !queued) tracksOpen = true
    }
    onAlbumChanged: showAlbum()
    onSeriesChanged: showAlbum()
    Timer {         // keep the panel's download progress and covers fresh
        interval: 1000; repeat: true; running: player.tracksOpen && player.visible
        onTriggered: player.episodeList = backend.episodes(backend.lessonId)
    }

    // ---- casting: the TV plays the video and this page is its remote (see caster.py)
    readonly property bool casting: caster.active
    readonly property real pos: casting ? caster.position : video.position
    readonly property real dur: casting && caster.duration > 0 ? caster.duration : video.duration
    readonly property bool isPaused: casting ? caster.state === "paused" : video.paused
    function togglePlay() { if (casting) caster.togglePause(); else video.togglePause() }
    function seekTo(s) { if (casting) caster.seek(s); else video.seekTo(s) }
    function seekBy(d) { if (casting) caster.seekBy(d); else video.seekBy(d) }
    function openCast() {
        caster.scan()
        castPopup.open()
    }
    function startCast(id) {
        castPopup.close()
        const t = selectedTrack("sub")      // a subtitle file you picked goes along to the TV
        if (caster.start(id, video.position, t && t.external ? t.file : "")) video.paused = true
    }
    function stopCast() {
        const p = caster.stop()
        if (p > 1) video.seekTo(p)
        video.paused = false
    }
    function castKindName(k) {
        return k === "chromecast" ? "Chromecast" : k === "airplay" ? "AirPlay" : qsTr("Smart TV (DLNA)")
    }
    function castNote(d) {
        if (d.kind === "chromecast") return qsTr("Chromecast · Sends subtitles too")
        if (d.kind === "airplay") return d.needsPin ? qsTr("AirPlay · Asks for a code the first time · No subtitles")
                                                    : qsTr("AirPlay · No subtitles")
        return qsTr("Smart TV (DLNA) · Subtitles depend on the TV")
    }
    function castError(e) {
        if (e === "no_pull") return qsTr("The TV couldn’t reach this computer. Allow %1 in Windows Firewall for private networks, and check the TV is on the same Wi-Fi.").arg(appName)
        return qsTr("Casting stopped: %1").arg(e)
    }
    Connections {
        target: caster
        function onChanged() {
            if (!caster.active || (caster.state !== "error" && caster.state !== "ended")) return
            const ended = caster.state === "ended"
            const msg = ended ? qsTr("Finished playing on %1.").arg(caster.deviceName) : player.castError(caster.error)
            const p = caster.stop()
            if (p > 1) video.seekTo(p)
            backend.toast(ended ? "info" : "error", msg)
        }
    }
    Connections {
        target: video
        function onAudioFallback(name) {
            backend.toast("info", qsTr("The sound output didn’t start, so the sound now plays through %1.").arg(name))
        }
    }
    // First thumbnail: a frame a little way in (past the black or title frames at the start).
    readonly property real thumbAt: video.duration > 0 ? Math.max(4, Math.min(60, video.duration * 0.1)) : 1e9
    property bool thumbTaken: false
    Connections {
        target: video
        function onPositionChanged() {
            if (!player.thumbTaken && !video.paused && video.position >= player.thumbAt) {
                player.thumbTaken = true
                backend.captureThumb(video, false)
            }
        }
    }
    function toggleFull() {
        if (full) appWindow.showNormal(); else appWindow.showFull()
    }
    // a player menu above its button; when the bar is narrow the buttons are folded into ⋯, so above that
    function openMenu(menu, btn) {
        const at = controls.fitButtons ? btn : moreBtn
        menu.popup(at, 0, -menu.implicitHeight - 8)
    }
    function poke() {
        controlsShown = true
        hideTimer.restart()
    }
    function tracks(kind) { return video.tracks.filter(t => t.type === kind) }
    function trackName(t) {
        let s = t.title || ""
        if (t.lang) s = s ? s + " (" + t.lang + ")" : t.lang
        return s || qsTr("Track %1").arg(t.id)
    }
    function selectedTrack(kind) {
        for (const t of video.tracks) if (t.type === kind && t.selected) return t
        return null
    }

    Rectangle { anchors.fill: parent; color: Theme.bg }

    // ------------------------------------------------------------------ top bar
    Rectangle {
        id: topBar
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: player.full || player.bare ? 0 : 60
        visible: !player.full && !player.bare
        color: Theme.side
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Theme.line }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 16
            spacing: 14
            // the library's sidebar next to the player (remembered)
            AppButton {
                kind: "soft"; compact: true; pill: true
                implicitHeight: 36; implicitWidth: 36
                iconName: "sidebar"; iconSize: 16
                ink: backend.playerSidebar ? Theme.accent : Theme.text
                Accessible.name: backend.playerSidebar ? qsTr("Hide sidebar") : qsTr("Show sidebar")
                onClicked: backend.playerSidebar = !backend.playerSidebar
            }
            // back to the library: a pill with a round arrow badge (fills with the accent and nudges left on hover)
            Button {
                id: backBtn
                implicitHeight: 36
                leftPadding: 5; rightPadding: 15; topPadding: 0; bottomPadding: 0
                hoverEnabled: true
                focusPolicy: Qt.StrongFocus
                text: qsTr("My videos")
                Accessible.name: text
                onClicked: player.leave()
                contentItem: Row {
                    spacing: 9
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 26; height: 26; radius: 13
                        color: backBtn.hovered ? Theme.accent : Qt.alpha(Theme.accent, 0.16)
                        Behavior on color { ColorAnimation { duration: 140 } }
                        Icon {
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: backBtn.hovered ? -2 : 0
                            Behavior on anchors.horizontalCenterOffset { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                            name: "back"; size: 15; stroke: 2.2
                            color: backBtn.hovered ? "white" : Theme.accent
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: backBtn.text
                        font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold
                        color: Theme.text
                    }
                }
                background: Rectangle {
                    radius: height / 2
                    color: backBtn.down ? Qt.tint(Theme.card, Qt.alpha(Theme.accent, 0.12))
                         : backBtn.hovered ? Qt.tint(Theme.card, Theme.hover) : Theme.card
                    border.width: 1
                    border.color: backBtn.hovered || backBtn.visualFocus ? Qt.alpha(Theme.accent, 0.55) : Theme.line
                    Behavior on border.color { ColorAnimation { duration: 140 } }
                }
            }
            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 26; color: Theme.line }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 3
                Text {
                    Layout.fillWidth: true
                    text: player.cur.title || player.cur.name || ""
                    font.family: Theme.font; font.pixelSize: 15; font.weight: Font.DemiBold; color: Theme.text
                    elide: Text.ElideRight
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    visible: player.series || fileName.text !== ""
                    // "Episode 2 of 4" as a small accent chip
                    Rectangle {
                        visible: player.series
                        implicitWidth: epChip.implicitWidth + 14
                        implicitHeight: 20
                        radius: 6
                        color: Theme.accentSoft
                        Text {
                            id: epChip
                            anchors.centerIn: parent
                            text: player.episodeLabel()
                            font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.accent
                        }
                    }
                    Text {
                        id: fileName
                        Layout.fillWidth: true
                        // an episode's own name; one video needs no second line (the badges show its format)
                        text: player.series ? (player.cur.videoTitle || player.cur.video || "") : ""
                        font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                        elide: Text.ElideMiddle
                    }
                }
            }
            // not on air: Go live puts what plays here on air at once, for everyone (the console picks who)
            AbstractButton {
                id: goLiveChip
                objectName: "playerGoLive"
                visible: !deck.live.on && player.ready && !player.casting
                enabled: !deck.liveStarting
                opacity: enabled ? 1 : 0.6
                implicitHeight: 36
                implicitWidth: goLiveRow.implicitWidth + 26
                hoverEnabled: true
                Accessible.name: qsTr("Go live")
                onClicked: deck.goLive(backend.lessonId)
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle {
                    radius: 18
                    color: goLiveChip.hovered ? Theme.live : Theme.liveSoft
                    border.width: 1; border.color: Theme.liveLine
                }
                contentItem: Item {
                    Row {
                        id: goLiveRow
                        anchors.centerIn: parent
                        spacing: 7
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "live"; size: 14; color: goLiveChip.hovered ? "white" : Theme.live }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: deck.liveStarting ? qsTr("Getting the video ready…") : qsTr("Go live")
                            font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold
                            color: goLiveChip.hovered ? "white" : Theme.text
                        }
                    }
                }
            }
            // on air: the LIVE chip opens the Live panel (who is watching, the chat, End live)
            AbstractButton {
                id: liveChip
                objectName: "playerLiveChip"
                visible: player.liveHere
                implicitHeight: 36
                implicitWidth: liveChipRow.implicitWidth + 26
                hoverEnabled: true
                Accessible.name: qsTr("Live room")
                onClicked: player.liveOpen = !player.liveOpen
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle {
                    radius: 18
                    color: player.liveOpen || liveChip.hovered ? Theme.live : Theme.liveSoft
                    border.width: 1; border.color: Theme.liveLine
                }
                contentItem: Item {
                    Row {
                        id: liveChipRow
                        anchors.centerIn: parent
                        spacing: 8
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "● LIVE"; font.family: Theme.font; font.pixelSize: 11; font.weight: Font.ExtraBold; color: player.liveOpen || liveChip.hovered ? "white" : Theme.live }
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "eye"; size: 13; color: player.liveOpen || liveChip.hovered ? "white" : Theme.text }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: (deck.live.people || []).length; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: player.liveOpen || liveChip.hovered ? "white" : Theme.text }
                    }
                }
            }
            // status pill -> opens the download drawer
            AbstractButton {
                id: pill
                hoverEnabled: true
                implicitHeight: 36
                leftPadding: 12; rightPadding: 14
                implicitWidth: leftPadding + pillRow.implicitWidth + rightPadding
                Accessible.name: qsTr("Download details")
                onClicked: player.drawer = !player.drawer
                readonly property bool done: (player.cur.progress || 0) >= 1
                readonly property bool own: !!player.cur.local        // the user's own file: no speed, no peers
                readonly property color dot: player.casting ? Theme.accent : done ? Theme.green : player.cur.state === "paused" ? Theme.amberDot : Theme.accent
                background: Rectangle {
                    radius: height / 2
                    color: player.drawer ? Theme.accentSoft : pill.hovered ? Theme.hover : Theme.card
                    border.width: 1
                    border.color: player.drawer ? Qt.alpha(Theme.accent, 0.45) : Theme.line
                    Behavior on color { ColorAnimation { duration: 120 } }
                }
                contentItem: RowLayout {
                    id: pillRow
                    spacing: 0
                    // status dot with a soft halo
                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        width: 16; height: 16; radius: 8
                        color: Qt.alpha(pill.dot, 0.20)
                        Rectangle { anchors.centerIn: parent; width: 8; height: 8; radius: 4; color: pill.dot }
                    }
                    Text {
                        Layout.leftMargin: 8
                        Layout.alignment: Qt.AlignVCenter
                        text: player.casting ? qsTr("Playing on %1").arg(caster.deviceName)
                            : pill.own ? qsTr("On this PC")
                            : pill.done ? ((backend.totals.upLimit || 0) < 0 || player.cur.state === "paused" || backend.allPaused ? qsTr("Downloaded · Not sharing") : qsTr("Downloaded · Sharing")) : qsTr("Downloaded %1%").arg(Math.floor((player.cur.progress || 0) * 100))
                        font.family: Theme.font; font.pixelSize: 13; font.weight: Font.Medium; color: Theme.text
                        font.features: { "tnum": 1 }
                    }
                    Rectangle {
                        visible: !pill.own
                        Layout.leftMargin: 12; Layout.rightMargin: 12
                        Layout.alignment: Qt.AlignVCenter
                        width: 1; height: 14; color: Theme.line
                    }
                    Icon {
                        visible: !pill.own
                        Layout.alignment: Qt.AlignVCenter
                        name: pill.done ? "up" : "down"; size: 14; stroke: 2; color: Theme.dim
                    }
                    Text {
                        visible: !pill.own
                        Layout.leftMargin: 4
                        Layout.alignment: Qt.AlignVCenter
                        Layout.minimumWidth: rateMetrics.advanceWidth   // keeps the pill from jumping as speeds change
                        text: Theme.rate(pill.done ? (player.cur.up || 0) : (player.cur.down || 0))
                        font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium; color: Theme.dim
                        font.features: { "tnum": 1 }
                        TextMetrics { id: rateMetrics; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium; text: "888.8 KB/s" }
                    }
                    // the peer count is its own button: it opens the Peers page on this video (the rest of the pill:
                    // the download drawer). A button inside the button takes the click, so the pill doesn't toggle too.
                    AbstractButton {
                        id: peersBtn
                        objectName: "playerPeersButton"
                        visible: !pill.own
                        Layout.leftMargin: 6
                        Layout.rightMargin: -8
                        Layout.alignment: Qt.AlignVCenter
                        hoverEnabled: true
                        implicitHeight: 26
                        leftPadding: 6; rightPadding: 8
                        implicitWidth: leftPadding + peersRow.implicitWidth + rightPadding
                        Accessible.name: qsTr("See the peers")
                        onClicked: if (player.appWindow) player.appWindow.openPeers(backend.lessonId)
                        background: Rectangle {
                            radius: height / 2
                            color: peersBtn.hovered ? Theme.accentSoft : "transparent"
                            Behavior on color { ColorAnimation { duration: 120 } }
                        }
                        contentItem: Row {
                            id: peersRow
                            spacing: 4
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "users"; size: 14; stroke: 2; color: peersBtn.hovered ? Theme.accent : Theme.dim
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: player.cur.peers || 0
                                font.family: Theme.font; font.pixelSize: 12; font.weight: Font.Medium
                                color: peersBtn.hovered ? Theme.accent : Theme.dim
                                font.features: { "tnum": 1 }
                            }
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ stage
    Rectangle {
        id: stage
        anchors {
            left: parent.left; top: topBar.bottom
            right: drawerPane.visible ? drawerPane.left : parent.right
            // the controls move into the HDR overlay window in fullscreen: anchor to them only while they are ours
            bottom: player.full || player.bare || controls.parent !== player ? parent.bottom : controls.top
        }
        color: "#050608"
        clip: true

        MpvVideo {
            id: video
            anchors.fill: parent
            source: backend.streamUrl
            upscale: backend.upscale
            smoothMotion: backend.smoothMotion
            fitMode: backend.pictureSize
            leveling: backend.autoVolume
            equalizer: backend.eqOn ? backend.eqGains : []
            soundSpace: backend.soundSpace
            spaceAmount: backend.soundSpaceAmount
            imageAdjust: backend.pictureAdjust
            subStyle: backend.subStyle
            // clear of the host's line in a live room, and of the fullscreen controls while they float over the picture
            subRaise: Math.max(player.barRaise, liveOverlay.visible ? liveOverlay.footRaise : 0)
            audioDevice: backend.audioDevice
            // HDR / RTX mode: mpv in a native HDR window (not while casting: the TV plays then)
            // (not under a dialog of the main window: Qt can't draw it over the native video, see Main.dialogOpen)
            nativeOutput: backend.hdrOutput && !player.casting && !player.bare && !(player.appWindow && player.appWindow.dialogOpen)
            overlay: stageOverlay
            rtxUpscale: backend.rtxUpscale
            rtxHdr: backend.rtxHdr
            onFileLoaded: {
                for (const s of backend.subtitleFiles()) video.addSubtitle(s)
                if (backend.resumeAt > 5) video.seekTo(backend.resumeAt)
            }
            meterOn: audioMeter.visible && audioMeter.hasSound && !player.casting
            // the music visualizer, or the faint spectrum behind the equalizer (EffectsPanel)
            spectrumOn: musicViz.visible || effectsPanel.spectrumShown || (player.mini && video.musicOnly && !player.casting)
            onErrorOccurred: (msg) => errorText.text = msg
            onEndReached: if (player.queued) {                 // a playlist: the same one again, or its next item
                if (player.casting) return
                if (backend.queueRepeat === "one") { video.seekTo(0); if (video.paused) video.togglePause() }
                else player.step(1)
            } else if (!player.casting && (player.cur.nextEpisode ?? -1) >= 0) {
                if (player.album) player.playEpisode(player.cur.nextEpisode)       // music plays on, no countdown
                else upNext.start()
            }
        }

        // Everything over the video. In HDR mode the video is a native window that nothing in this window can
        // cover, so this layer moves into stageOverlay, a transparent window MpvVideo keeps over the stage.
        Item {
            id: stageUi
            parent: video.nativeActive ? stageOverlay.contentItem : stage
            anchors.fill: parent

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: player.mini ? Qt.PointingHandCursor : player.full && !player.controlsShown ? Qt.BlankCursor : Qt.ArrowCursor
                onPositionChanged: player.poke()
                onPressed: if (video.nativeActive) player.appWindow.requestActivate()   // the overlay never takes focus
                onClicked: {
                    if (player.mini) { player.appWindow.miniPlayer = false; return }      // the small picture: back to the player
                    player.poke(); if (player.ready && !player.casting) video.togglePause()
                }
                onDoubleClicked: if (player.mini) return; else if (player.pip) player.togglePip(); else player.toggleFull()
            }

            // the picture of the moment the mouse points at on the seek bar, over the bottom of the video
            FilmPeek {
                id: filmPeek
                bar: seek
                z: 5
                // the seek bar starts 20 px into the controls; fullscreen's controls float 24 px in and stand over the video
                readonly property real barX: (player.full ? 24 : 0) + 20
                x: Math.max(8, Math.min(parent.width - width - 8, barX + seek.hoverX - width / 2))
                y: parent.height - height - 8 - (player.full ? 24 + controls.height : 0)
                aim: barX + seek.hoverX - x
            }

            // on air: the room's chat and the phones' hearts over the video, and the host's own line
            LiveOverlay {
                id: liveOverlay
                anchors.fill: parent
                visible: player.liveHere && !player.bare
                canType: !video.nativeActive          // HDR mode's overlay window takes no keyboard: the Live panel's
                bottomGap: player.full && player.controlsShown ? controls.height + 24 : 0
                subTop: player.subTop
            }

            // Picture in picture: drag the video to move the window, the corners resize it; on hover, play/pause,
            // ±10 s, back to the app and close, and a thin progress line
            Item {
                id: pipUi
                anchors.fill: parent
                visible: player.pip
                readonly property bool shown: pipHover.hovered || pipMove.active
                HoverHandler { id: pipHover }
                DragHandler {
                    id: pipMove
                    target: null
                    onActiveChanged: if (active) player.appWindow.startSystemMove()
                }
                Rectangle {
                    anchors.fill: parent
                    opacity: pipUi.shown ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 140 } }
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.55) }
                        GradientStop { position: 0.35; color: Qt.rgba(0, 0, 0, 0.1) }
                        GradientStop { position: 0.7; color: Qt.rgba(0, 0, 0, 0.1) }
                        GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.6) }
                    }
                    Row {
                        anchors { top: parent.top; right: parent.right; margins: 6 }
                        spacing: 2
                        PipButton { iconName: "pipExit"; tip: qsTr("Back to the app"); onClicked: player.togglePip() }
                        PipButton { iconName: "close"; tip: qsTr("Close"); onClicked: { player.togglePip(); player.quit() } }
                    }
                    Row {
                        anchors.centerIn: parent
                        spacing: 14
                        PipButton { iconName: "replay"; tip: qsTr("Back 10 s"); enabled: !player.casting; onClicked: player.seekBy(-10) }
                        PipButton {
                            big: true
                            iconName: video.paused ? "play" : "pauseFill"
                            tip: video.paused ? qsTr("Play") : qsTr("Pause")
                            onClicked: player.togglePlay()
                        }
                        PipButton { iconName: "forward"; tip: qsTr("Forward 10 s"); enabled: !player.casting; onClicked: player.seekBy(10) }
                    }
                    Text {
                        anchors { left: parent.left; bottom: parent.bottom; leftMargin: 10; bottomMargin: 10 }
                        text: Theme.time(player.pos) + " / " + Theme.time(player.dur)
                        font.family: Theme.mono; font.pixelSize: 11; color: "white"
                    }
                }
                Rectangle {          // progress, always there
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: pipUi.shown ? 4 : 2
                    color: Qt.rgba(1, 1, 1, 0.2)
                    Rectangle { width: player.dur > 0 ? parent.width * player.pos / player.dur : 0; height: parent.height; color: Theme.accent }
                }
                // resize from the corners (the window has no frame)
                Repeater {
                    model: [[Qt.TopEdge | Qt.LeftEdge, 0, 0, Qt.SizeFDiagCursor], [Qt.TopEdge | Qt.RightEdge, 1, 0, Qt.SizeBDiagCursor],
                            [Qt.BottomEdge | Qt.LeftEdge, 0, 1, Qt.SizeBDiagCursor], [Qt.BottomEdge | Qt.RightEdge, 1, 1, Qt.SizeFDiagCursor]]
                    MouseArea {
                        required property var modelData
                        width: 14; height: 14
                        x: modelData[1] ? pipUi.width - width : 0
                        y: modelData[2] ? pipUi.height - height : 0
                        cursorShape: modelData[3]
                        onPressed: player.appWindow.startSystemResize(modelData[0])
                    }
                }
            }

            // a file with no picture (music, or music with a cover image): draw the sound instead
            MusicVisualizer {
                id: musicViz
                anchors.fill: parent
                visible: video.musicOnly && !player.casting
                mpv: video
                mode: backend.visualizer
                cover: player.nowCover
                chrome: (!player.full || player.controlsShown) && !player.bare
                onPicked: (m) => backend.visualizer = m
            }

            // Z cycles the picture size: say which one, briefly, over the picture
            Rectangle {
                id: sizeToast
                anchors { top: parent.top; topMargin: 18; horizontalCenter: parent.horizontalCenter }
                width: sizeToastRow.implicitWidth + 28; height: 36; radius: 18
                color: Qt.rgba(0.04, 0.05, 0.08, 0.82)
                border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.12)
                opacity: sizeToastTimer.running ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: 220 } }
                Row {
                    id: sizeToastRow
                    anchors.centerIn: parent
                    spacing: 8
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: player.sizeIcon(backend.pictureSize); size: 16; color: Theme.accent }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: player.sizeName(backend.pictureSize)
                        font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: "#F2F4F8"
                    }
                }
                Timer { id: sizeToastTimer; interval: 1600 }
            }

            // Waiting for metadata / the first pieces
            Column {
                anchors.centerIn: parent
                spacing: 16
                visible: !player.ready
                BusyIndicator {
                    anchors.horizontalCenter: parent.horizontalCenter
                    running: parent.visible && backend.phase !== "error" && player.cur.state !== "full"
                    palette.dark: "#8B93FF"
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: player.cur.state === "full" ? qsTr("Storage limit reached")
                        : backend.phase === "error" && player.cur.local ? qsTr("The file isn’t there now.")
                        : backend.phase === "metadata" ? qsTr("Looking for peers who have this video…")
                        : backend.phase === "error" ? qsTr("This video can’t be played.")
                        : qsTr("Getting the start of the video…")
                    font.family: Theme.font; font.pixelSize: 17; font.weight: Font.DemiBold; color: "#ECEEF2"
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(460, stage.width - 48)
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: player.cur.state === "full"
                          ? qsTr("Downloads are paused. Remove videos you’ve finished, or raise the limit.")
                          : player.cur.local ? (backend.phase === "error" ? qsTr("It was moved, or its drive is off.") : "")
                          : backend.phase === "metadata"
                          ? qsTr("Make sure at least one computer that has it is online.")
                          : qsTr("Playback starts in a moment. The rest keeps downloading while you watch.")
                    font.family: Theme.font; font.pixelSize: 13; color: "#9AA3B2"
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: player.cur.state !== "full" && !player.cur.local
                    text: qsTr("%n peer(s)", "", player.cur.peers || 0) + " · ↓ " + Theme.rate(player.cur.down || 0)
                    font.family: Theme.mono; font.pixelSize: 12; color: "#8A93A3"
                }
                AppButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: player.cur.state === "full"
                    kind: "primary"; compact: true; iconName: "folder"
                    text: qsTr("Storage settings")
                    onClicked: { player.quit(); player.appWindow.openStorage() }
                }
            }

            // Seeking into a part that isn't downloaded yet
            Rectangle {
                anchors.centerIn: parent
                visible: player.ready && video.buffering && !player.casting
                implicitWidth: bufRow.implicitWidth + 32
                height: 44; radius: 22
                color: Qt.rgba(0.07, 0.08, 0.1, 0.85)
                Row {
                    id: bufRow
                    anchors.centerIn: parent
                    spacing: 10
                    BusyIndicator { width: 22; height: 22; running: parent.parent.visible; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: player.cur.state === "full" ? qsTr("Storage limit reached") : qsTr("Loading this part first…")
                        font.family: Theme.font; font.pixelSize: 14; color: "white"
                    }
                }
            }

            // Big play button while paused
            Rectangle {
                anchors.centerIn: parent
                visible: player.ready && video.paused && !video.buffering && !player.casting && !player.mini
                width: 84; height: 84; radius: 42
                color: Theme.primary
                Icon { anchors.centerIn: parent; anchors.horizontalCenterOffset: 3; name: "play"; filled: true; size: 34; color: "white" }
            }

            // Casting: what the TV is doing (design board "Playing on TV")
            Rectangle {
                anchors.fill: parent
                visible: player.casting
                color: "#050608"
                MouseArea { anchors.fill: parent }      // the video underneath is paused; clicks stay here
                Column {
                    anchors.centerIn: parent
                    width: Math.min(480, parent.width - 48)
                    spacing: 14
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 96; height: 96; radius: 28
                        color: "#1A1E27"; border.color: "#2A2F3A"
                        Icon { anchors.centerIn: parent; name: "tv"; size: 48; stroke: 1.6; color: "#8B93FF" }
                        BusyIndicator {
                            anchors.centerIn: parent; width: 120; height: 120
                            running: visible
                            visible: ["connecting", "buffering"].indexOf(caster.state) >= 0
                            palette.dark: "#8B93FF"
                        }
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: caster.state === "connecting" ? qsTr("Connecting to %1…").arg(caster.deviceName)
                            : caster.state === "pin" ? qsTr("Pair with %1").arg(caster.deviceName)
                            : qsTr("Playing on %1").arg(caster.deviceName)
                        font.family: Theme.font; font.pixelSize: 22; font.weight: Font.DemiBold; color: "#ECEEF2"
                    }
                    // One-time AirPlay pairing: the TV shows a code
                    Column {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: caster.state === "pin"
                        spacing: 10
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: caster.error === "wrong_pin" ? qsTr("That code didn’t match. Type the new code on the TV.")
                                                               : qsTr("Type the code shown on the TV.")
                            font.family: Theme.font; font.pixelSize: 13; color: caster.error === "wrong_pin" ? "#FFB4A8" : "#A9B1BE"
                        }
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 8
                            TextField {
                                id: pinField
                                width: 140; height: 40
                                horizontalAlignment: TextInput.AlignHCenter
                                font.family: Theme.mono; font.pixelSize: 18; font.letterSpacing: 4
                                color: "#ECEEF2"
                                placeholderText: "0000"
                                placeholderTextColor: "#4D5563"
                                inputMethodHints: Qt.ImhDigitsOnly
                                validator: RegularExpressionValidator { regularExpression: /[0-9]{0,8}/ }
                                background: Rectangle { radius: 10; color: "#1A1E27"; border.color: pinField.activeFocus ? "#8B93FF" : "#2A2F3A" }
                                onAccepted: if (text.length >= 4) { caster.sendPin(text); text = "" }
                                onVisibleChanged: if (visible) forceActiveFocus()
                            }
                            AppButton {
                                text: qsTr("Pair")
                                enabled: pinField.text.length >= 4
                                onClicked: { caster.sendPin(pinField.text); pinField.text = "" }
                            }
                        }
                    }
                    Text {
                        width: parent.width
                        visible: caster.state !== "pin"
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        lineHeight: 1.3
                        text: caster.state === "buffering" ? qsTr("The TV is loading the video. Parts that aren’t downloaded yet load first.")
                            : qsTr("The TV pulls the video straight from this computer over Wi-Fi. Use the controls below as a remote. Keep the app open until you finish.")
                        font.family: Theme.font; font.pixelSize: 13; color: "#A9B1BE"
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: caster.state !== "pin" && caster.state !== "connecting"
                        implicitWidth: chipText.implicitWidth + 24; height: 26; radius: 13
                        color: "#1A1E27"; border.color: "#2A2F3A"
                        Text {
                            id: chipText
                            anchors.centerIn: parent
                            text: player.castKindName(caster.kind) + " · "
                                  + (caster.subtitles ? qsTr("Subtitles: sent along")
                                     : caster.kind === "airplay" ? qsTr("Subtitles: not supported") : qsTr("Subtitles: off"))
                            font.family: Theme.font; font.pixelSize: 12; color: "#C9CED8"
                        }
                    }
                    AbstractButton {
                        anchors.horizontalCenter: parent.horizontalCenter
                        implicitHeight: 40
                        leftPadding: 16; rightPadding: 16
                        hoverEnabled: true
                        onClicked: player.stopCast()
                        background: Rectangle { radius: 10; color: parent.hovered ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.06); border.color: Qt.rgba(1, 1, 1, 0.2) }
                        contentItem: Item {
                            implicitWidth: stopRow.implicitWidth
                            implicitHeight: stopRow.implicitHeight
                            Row {
                                id: stopRow
                                anchors.centerIn: parent
                                spacing: 8
                                Rectangle { width: 11; height: 11; radius: 2; color: "#ECEEF2"; anchors.verticalCenter: parent.verticalCenter }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: caster.state === "pin" ? qsTr("Cancel") : qsTr("Stop casting and play here")
                                    font.family: Theme.font; font.pixelSize: 13; color: "#ECEEF2"
                                }
                            }
                        }
                    }
                }
            }

            // Video info (V): the picture's format and how it is shown, live
            VideoInfoPanel {
                visible: player.videoPanel && player.ready && !player.casting
                // fullscreen puts the title in the top-left corner: start below it, so the two never overlap
                anchors { left: parent.left; top: parent.top; margins: 16; topMargin: player.full ? 64 : 16 }
                mpv: video
                upscaleLabel: player.upscaleName(backend.upscale)
                onClosed: player.videoPanel = false
            }

            // Up next: an episode ended and the series has another one (design board "Up next")
            Rectangle {
                id: upNext
                property int remaining: 0
                readonly property int seconds: 8
                function start() { remaining = seconds; visible = true; upNextTimer.restart() }
                function cancel() { visible = false; upNextTimer.stop() }
                visible: false
                anchors { right: parent.right; bottom: parent.bottom; margins: 24 }
                width: 340
                height: upCol.implicitHeight + 32
                radius: 16
                color: Qt.rgba(0.07, 0.08, 0.1, 0.92)
                border.color: Qt.rgba(1, 1, 1, 0.12)
                Timer {
                    id: upNextTimer
                    interval: 1000; repeat: true
                    onTriggered: if (--upNext.remaining <= 0) { stop(); player.playEpisode(player.cur.nextEpisode) }
                }
                ColumnLayout {
                    id: upCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
                    spacing: 6
                    Text {
                        text: qsTr("Up next in %n second(s)", "", upNext.remaining)
                        font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#8B93FF"
                        font.features: { "tnum": 1 }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Episode %1").arg((player.cur.episodeNo || 0) + 1)
                        font.family: Theme.font; font.pixelSize: 16; font.weight: Font.DemiBold; color: "#ECEEF2"
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: player.cur.nextName || ""
                        font.family: Theme.font; font.pixelSize: 12; color: "#A9B1BE"
                        elide: Text.ElideMiddle
                    }
                    Rectangle {
                        Layout.fillWidth: true; Layout.topMargin: 2
                        height: 3; radius: 2; color: Qt.rgba(1, 1, 1, 0.15)
                        Rectangle {
                            height: parent.height; radius: 2; color: "#8B93FF"
                            width: parent.width * (1 - upNext.remaining / upNext.seconds)
                            Behavior on width { NumberAnimation { duration: 1000 } }
                        }
                    }
                    RowLayout {
                        Layout.topMargin: 8
                        spacing: 8
                        AppButton { compact: true; iconName: "skipNext"; text: qsTr("Play now"); onClicked: player.playEpisode(player.cur.nextEpisode) }
                        AppButton { kind: "ghost"; compact: true; text: qsTr("Cancel"); ink: "#ECEEF2"; onClicked: upNext.cancel() }
                    }
                }
            }

            Text {
                id: errorText
                visible: text !== ""
                anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 20 }
                color: "#FFB4A8"
                font.family: Theme.font; font.pixelSize: 13
            }

            // Title over the video in fullscreen
            Rectangle {
                visible: player.full && player.controlsShown
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 72
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.6) }
                    GradientStop { position: 1; color: "transparent" }
                }
                Text {
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 22 }
                    elide: Text.ElideRight
                    text: (player.cur.title || player.cur.name || "") + (player.series ? "  ·  " + player.episodeLabel() : "")
                    font.family: Theme.font; font.pixelSize: 16; font.weight: Font.DemiBold; color: "white"
                }
            }
        }
    }

    // HDR mode: the transparent window over the native video. MpvVideo places and shows it; it never takes the
    // keyboard focus, so the shortcuts stay with the app window.
    Window {
        id: stageOverlay
        transientParent: player.appWindow
        flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.NoDropShadowWindowHint
        color: "transparent"
        visible: false
    }

    // ------------------------------------------------------------------ controls
    Rectangle {
        id: controls
        // fullscreen floats the controls over the video: in HDR mode that is the overlay window
        parent: video.nativeActive && player.full ? stageOverlay.contentItem : player
        z: 1
        anchors {
            left: parent.left
            right: parent === player && drawerPane.visible ? drawerPane.left : parent.right
            bottom: parent.bottom
            margins: player.full ? 24 : 0
        }
        height: 104 + (seek.implicitHeight - 22)
        radius: player.full ? 18 : 0
        color: player.full ? Qt.rgba(0.07, 0.08, 0.1, 0.82) : Theme.bar
        visible: (!player.full || player.controlsShown) && !player.bare
        // narrow (the sidebar and the drawer open): drop the volume slider, then ±10 s, then the time
        // narrow: fold speed, picture, subtitles, audio, episodes and cast into ⋯ first (the time and the picture
        // and sound panel matter more), then drop the volume slider, ±10 s and the time
        readonly property bool fitButtons: width >= 1220
        readonly property bool fitSlider: width >= 860
        readonly property bool fitSkips: width >= 760
        readonly property bool fitTime: width >= 660
        readonly property color ink: player.full ? "white" : Theme.text
        readonly property color dimInk: player.full ? "#C9CED8" : Theme.dim
        Rectangle { visible: !player.full; anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Theme.line }
        HoverHandler { onHoveredChanged: if (hovered) player.poke() }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            anchors.topMargin: 10
            anchors.bottomMargin: 12
            spacing: 6

            SeekBar {
                id: seek
                Layout.fillWidth: true
                film: player.filmSource
                tipOn: !filmPeek.on
                position: player.pos
                duration: player.dur
                segments: backend.segments
                onVideo: player.full
                enabled: player.ready && (!player.casting || caster.duration > 0)
                onSeek: (s) => player.seekTo(s)
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                // play / pause
                AbstractButton {
                    id: playBtn
                    implicitWidth: 48; implicitHeight: 48
                    enabled: player.ready
                    hoverEnabled: true
                    Accessible.name: player.isPaused ? qsTr("Play") : qsTr("Pause")
                    onClicked: player.togglePlay()
                    background: Rectangle {
                        radius: 24
                        color: parent.down ? Qt.darker(Theme.primary, 1.08) : parent.hovered ? Theme.primaryHover : Theme.primary
                    }
                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: player.isPaused ? 2 : 0
                            name: player.isPaused ? "play" : "pauseFill"; filled: true; size: 20; color: "white"
                        }
                    }
                }
                CtrlButton { visible: controls.fitSkips; iconName: "replay"; label: "10"; tip: qsTr("Back 10 seconds") + "  (←)"; onClicked: player.seekBy(-10) }
                CtrlButton { visible: controls.fitSkips; iconName: "forward"; label: "10"; tip: qsTr("Forward 10 seconds") + "  (→)"; onClicked: player.seekBy(10) }
                CtrlButton {
                    visible: player.queued
                    enabled: player.canPrev
                    opacity: enabled ? 1 : 0.4
                    iconName: "skipPrev"
                    tip: qsTr("Previous in the playlist") + "  (P)"
                    onClicked: player.step(-1)
                }
                CtrlButton {
                    visible: player.series || player.queued
                    enabled: player.canNext
                    opacity: enabled ? 1 : 0.4
                    iconName: "skipNext"
                    tip: (player.queued ? qsTr("Next in the playlist") : player.album ? qsTr("Next track") : qsTr("Next episode")) + "  (N)"
                    onClicked: player.step(1)
                }

                CtrlButton {
                    iconName: video.muted || video.volume === 0 ? "mute" : video.volume < 50 ? "volumeLow" : "volume"
                    tip: (video.muted ? qsTr("Unmute") : qsTr("Mute")) + "  (M)"
                    Layout.leftMargin: 6
                    enabled: !player.casting
                    opacity: enabled ? 1 : 0.4
                    onClicked: video.muted = !video.muted
                }
                Slider {
                    id: vol
                    visible: controls.fitSlider
                    Layout.preferredWidth: 110
                    from: 0; to: 200; stepSize: 5
                    enabled: !player.casting
                    opacity: enabled ? 1 : 0.4
                    value: video.volume
                    onMoved: { video.volume = value; if (video.muted) video.muted = false }
                    Accessible.name: qsTr("Volume")
                    background: Rectangle {
                        x: vol.leftPadding; y: vol.topPadding + vol.availableHeight / 2 - height / 2
                        width: vol.availableWidth; height: 4; radius: 2
                        color: player.full ? Qt.rgba(1, 1, 1, 0.25) : Theme.track
                        Rectangle { width: vol.visualPosition * parent.width; height: parent.height; radius: 2; color: vol.value > 100 ? Theme.amberDot : Theme.accent }
                        Rectangle { x: parent.width / 2 - 1; y: -3; width: 2; height: 10; radius: 1; color: controls.dimInk; opacity: 0.5 }
                    }
                    handle: Rectangle {
                        x: vol.leftPadding + vol.visualPosition * (vol.availableWidth - width)
                        y: vol.topPadding + vol.availableHeight / 2 - height / 2
                        width: 14; height: 14; radius: 7; color: "white"
                        border.color: vol.value > 100 ? Theme.amberDot : Theme.accent; border.width: 3
                    }
                }

                Text {
                    visible: controls.fitTime
                    Layout.leftMargin: 12
                    text: Theme.time(player.pos) + " / " + Theme.time(player.dur)
                    font.family: Theme.mono; font.pixelSize: 13; color: controls.dimInk
                }
                // the sound: audio system, speaker map and live wave (fills the space between the buttons)
                AudioMeter {
                    id: audioMeter
                    objectName: "audioMeter"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 48
                    mpv: video
                    visible: !player.casting && player.ready
                    ink: controls.ink
                    dimInk: controls.dimInk
                    onVideo: player.full
                    onVideoClicked: player.videoPanel = !player.videoPanel
                }

                CtrlButton {
                    objectName: "queueButton"
                    visible: player.queued && !player.full
                    iconName: "playlist"
                    on: player.queueOpen
                    tip: qsTr("Playlist")
                    onClicked: player.queueOpen = !player.queueOpen
                }
                CtrlButton {
                    id: episodesBtn
                    visible: player.series && controls.fitButtons
                    iconName: "episodes"
                    on: episodesPopup.opened || player.tracksOpen
                    tip: (player.album ? qsTr("Tracks") : qsTr("Episodes")) + "  (E)"
                    onClicked: player.openEpisodes()
                }
                CtrlButton {
                    id: speedBtn
                    visible: controls.fitButtons
                    enabled: !player.casting
                    opacity: enabled ? 1 : 0.4
                    label: video.speed === 1 ? "1×" : video.speed + "×"
                    wide: true
                    tip: qsTr("Playback speed") + "  ([ ])"
                    onClicked: player.openMenu(speedMenu, speedBtn)
                }
                CtrlButton {
                    id: picBtn
                    visible: controls.fitButtons
                    enabled: !player.casting
                    opacity: enabled ? 1 : 0.4
                    iconName: "sparkle"
                    on: !player.casting && (backend.upscale !== "standard" || backend.smoothMotion)
                    tip: qsTr("Picture quality") + "  (U)"
                    onClicked: player.openPicture()
                }
                CtrlButton {
                    id: subBtn
                    visible: controls.fitButtons
                    enabled: !player.casting
                    opacity: enabled ? 1 : 0.4
                    iconName: "cc"
                    on: !player.casting && player.selectedTrack("sub") !== null
                    tip: qsTr("Subtitles") + "  (S)"
                    onClicked: player.openMenu(subMenu, subBtn)
                }
                CtrlButton {
                    id: audioBtn
                    visible: controls.fitButtons
                    enabled: !player.casting
                    opacity: enabled ? 1 : 0.4
                    iconName: "audio"
                    tip: qsTr("Audio")
                    onClicked: player.openMenu(audioMenu, audioBtn)
                }
                CtrlButton {
                    id: moreBtn
                    iconName: "more"
                    on: !controls.fitButtons && (player.casting || moreMenu.opened)
                    tip: qsTr("More")
                    onClicked: moreMenu.popup(moreBtn, 0, -moreMenu.implicitHeight - 8)
                }
                CtrlButton {
                    id: castBtn
                    visible: controls.fitButtons
                    iconName: "tv"
                    on: player.casting || castPopup.opened
                    enabled: player.ready
                    tip: qsTr("Cast to TV") + "  (C)"
                    onClicked: player.openCast()
                }
                CtrlButton {
                    iconName: "pip"
                    visible: controls.fitButtons
                    enabled: player.ready && !player.casting
                    opacity: enabled ? 1 : 0.4
                    tip: qsTr("Picture in picture") + "  (Ctrl+P)"
                    onClicked: player.togglePip()
                }
                CtrlButton {
                    iconName: player.full ? "exitFull" : "full"
                    tip: (player.full ? qsTr("Exit fullscreen") : qsTr("Fullscreen")) + "  (F)"
                    onClicked: player.toggleFull()
                }
            }
        }
    }

    // ------------------------------------------------------------------ drawer
    Rectangle {
        id: drawerPane
        visible: (player.drawer || player.tracksOpen || player.effectsOpen || player.liveOpen || player.queueOpen) && !player.full && !player.bare
        width: player.tracksOpen || player.effectsOpen || player.liveOpen || player.queueOpen ? 400 : 340
        anchors { top: topBar.bottom; bottom: parent.bottom; right: parent.right }
        color: Theme.side
        Rectangle { anchors { top: parent.top; bottom: parent.bottom; left: parent.left } width: 1; color: Theme.line }

        LivePanel {
            id: livePanel
            anchors.fill: parent
            visible: player.liveOpen
            z: 3
            leaving: player.leaveAfterEnd
            onClose: { player.liveOpen = false; player.leaveAfterEnd = false; asking = false }
            onKeep: player.leaveAfterEnd = false
        }

        TrackPanel {
            id: trackPanel
            anchors.fill: parent
            visible: player.tracksOpen
            z: 2
            tracks: player.episodeList
            albumName: player.cur.title || player.cur.name || ""
            video: !player.album
            poster: player.cur.thumb || ""
            playing: !video.paused
            onPick: (index) => player.playEpisode(index)
            onWant: (index, wanted) => {
                backend.setFileWanted(backend.lessonId, index, wanted)
                player.episodeList = backend.episodes(backend.lessonId)
            }
            onList: (index, title) => player.appWindow.addToPlaylist(backend.lessonId, index, title)
            onClose: player.tracksOpen = false
        }

        QueuePanel {
            id: queuePanel
            objectName: "queuePanel"
            anchors.fill: parent
            visible: player.queueOpen
            z: 2
            playing: !video.paused
            onPick: (at) => player.queuePick(at)
            onClose: player.queueOpen = false
        }

        EffectsPanel {
            id: effectsPanel
            anchors.fill: parent
            visible: player.effectsOpen && tab !== "subs"
            z: 2
            casting: player.casting
            mpv: video
            onClose: player.effectsOpen = false
        }
        // Subtitles menu ▸ Subtitle style…: the same slot, as Effects' third page (openEffects("subs"))
        SubtitleStylePanel {
            anchors.fill: parent
            visible: player.effectsOpen && effectsPanel.tab === "subs"
            z: 2
            casting: player.casting
            onClose: player.effectsOpen = false
        }

        Flickable {
            visible: !player.tracksOpen && !player.effectsOpen && !player.liveOpen && !player.queueOpen
            anchors.fill: parent
            anchors.margins: 20
            contentHeight: dcol.implicitHeight
            clip: true
            ColumnLayout {
                id: dcol
                width: parent.width
                spacing: 16
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: player.cur.local ? qsTr("Your own file") : qsTr("Download & sharing"); font.family: Theme.font; font.pixelSize: 16; font.weight: Font.Bold; color: Theme.text; Layout.fillWidth: true }
                    AppButton { kind: "ghost"; compact: true; iconName: "close"; implicitWidth: 32; Accessible.name: qsTr("Close"); onClicked: player.drawer = false }
                }
                // no torrent: where it is and how big, nothing that downloads or is shared
                Text {
                    visible: !!player.cur.local
                    Layout.fillWidth: true
                    text: qsTr("It plays from where it is on this PC. The app never copies or deletes it, and peers don’t get it.")
                    wrapMode: Text.Wrap
                    font.family: Theme.font; font.pixelSize: 13; color: Theme.dim
                }
                Text {
                    visible: !!player.cur.local
                    Layout.fillWidth: true
                    text: (player.cur.location || "") + "\n" + Theme.bytes(player.cur.size || 0)
                    wrapMode: Text.WrapAnywhere
                    font.family: Theme.mono; font.pixelSize: 12; color: Theme.dim
                }
                Text { visible: !player.cur.local
                    text: Math.floor((player.cur.progress || 0) * 100) + "%"
                    font.family: Theme.font; font.pixelSize: 34; font.weight: Font.Bold; color: Theme.text
                }
                Text { visible: !player.cur.local
                    text: Theme.bytes(player.cur.done || 0) + " / " + Theme.bytes(player.cur.size || 0)
                    font.family: Theme.mono; font.pixelSize: 12; color: Theme.dim
                    Layout.topMargin: -12
                }
                GridLayout { visible: !player.cur.local
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 10
                    rowSpacing: 10
                    Stat { label: qsTr("↓ Download speed"); value: Theme.rate(player.cur.down || 0) }
                    Stat { label: qsTr("↑ Sending to others"); value: Theme.rate(player.cur.up || 0) }
                    Stat { label: qsTr("Peers connected"); value: (player.cur.peers || 0) + "" }
                    Stat { label: qsTr("Shared in total"); value: Theme.bytes(player.cur.uploaded || 0) }
                }
                Text { visible: !player.cur.local; text: qsTr("File pieces"); font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text }
                Grid { visible: !player.cur.local
                    Layout.fillWidth: true
                    columns: 25
                    spacing: 2
                    Repeater {
                        model: backend.cells.length ? backend.cells : 100
                        Rectangle {
                            width: (dcol.width - 48) / 25; height: 10; radius: 2
                            readonly property int v: backend.cells.length ? modelData : 0
                            color: v === 2 ? Theme.have : v === 3 ? Theme.amberDot : v === 1 ? Qt.tint(Theme.track, Qt.rgba(0.5, 0.55, 0.65, 0.35)) : Theme.track
                        }
                    }
                }
                Flow { visible: !player.cur.local
                    Layout.fillWidth: true
                    spacing: 14
                    Legend { swatch: Theme.have; text: qsTr("Downloaded") }
                    Legend { swatch: Theme.amberDot; text: qsTr("Rushing") }
                    Legend { swatch: Theme.track; text: qsTr("Not yet") }
                }
                // ---- control the transfers while you watch
                Text { visible: !player.cur.local; text: qsTr("This video"); font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text; Layout.topMargin: 4 }
                ControlRow { visible: !player.cur.local
                    objectName: "videoTransfer"
                    readonly property bool done: (player.cur.progress || 0) >= 1
                    readonly property bool paused: player.cur.state === "paused"
                    iconName: done ? "share" : "down"
                    title: done ? qsTr("Share this video") : qsTr("Download this video")
                    note: done ? (paused ? qsTr("Not sharing. It still plays from your computer.")
                                         : qsTr("Others can get it from you while %1 is open.").arg(appName))
                               : (paused ? qsTr("Paused. Playback stops at the first part that isn’t here yet.")
                                         : qsTr("Downloads while you watch, the part you’re at first."))
                    on: !paused
                    onClicked: backend.setPaused(backend.lessonId, on)
                }
                Text { visible: !player.cur.local; text: qsTr("All videos"); font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text; Layout.topMargin: 4 }
                ControlRow { visible: !player.cur.local
                    objectName: "allTransfer"
                    iconName: "up"
                    title: qsTr("Share with peers")
                    note: backend.allPaused ? qsTr("Paused for every video. Downloads wait too.")
                                            : qsTr("Every finished video is shared while %1 is open.").arg(appName)
                    on: !backend.allPaused
                    onClicked: backend.setAllPaused(on)
                }
                // speed limits for everything (same menu as the sidebar's Online card)
                AbstractButton { visible: !player.cur.local
                    id: limitsBtn
                    objectName: "limitsButton"
                    Layout.fillWidth: true
                    implicitHeight: limitsRow.implicitHeight + 22
                    hoverEnabled: true
                    onClicked: playerLimits.popup(limitsBtn, 0, limitsBtn.height + 6)
                    background: Rectangle {
                        radius: 12
                        color: limitsBtn.hovered ? Theme.card2 : Theme.bg
                        border.width: 1; border.color: limitsBtn.hovered ? Theme.accent : Theme.line
                    }
                    contentItem: RowLayout {
                        id: limitsRow
                        spacing: 10
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                        Icon { name: "speed"; size: 16; color: (backend.totals.downLimit || backend.totals.upLimit) ? Theme.accent : Theme.dim }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text { text: qsTr("Speed limits"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text }
                            Text {
                                Layout.fillWidth: true
                                text: "↓ " + playerLimits.limitName(backend.totals.downLimit || 0)
                                      + "    ↑ " + playerLimits.limitName(backend.totals.upLimit || 0)
                                elide: Text.ElideRight
                                font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                            }
                        }
                        Icon { name: "chevron"; size: 14; color: Theme.dim }
                    }
                }
                // this video's own limits (0 = the same as all videos)
                AbstractButton { visible: !player.cur.local
                    id: videoLimitsBtn
                    readonly property bool own: (player.cur.down_limit || 0) > 0 || (player.cur.up_limit || 0) > 0
                    function short(v) { return v > 0 ? Theme.rate(v) : qsTr("Same as all videos") }
                    Layout.fillWidth: true
                    implicitHeight: videoLimitsRow.implicitHeight + 22
                    hoverEnabled: true
                    onClicked: videoLimits.popup(videoLimitsBtn, 0, videoLimitsBtn.height + 6)
                    background: Rectangle {
                        radius: 12
                        color: videoLimitsBtn.hovered ? Theme.card2 : Theme.bg
                        border.width: 1; border.color: videoLimitsBtn.hovered ? Theme.accent : Theme.line
                    }
                    contentItem: RowLayout {
                        id: videoLimitsRow
                        spacing: 10
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                        Icon { name: "speed"; size: 16; color: videoLimitsBtn.own ? Theme.accent : Theme.dim }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text { text: qsTr("Limits for this video"); font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text }
                            Text {
                                Layout.fillWidth: true
                                text: "↓ " + videoLimitsBtn.short(player.cur.down_limit || 0) + "    ↑ " + videoLimitsBtn.short(player.cur.up_limit || 0)
                                elide: Text.ElideRight
                                font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
                            }
                        }
                        Icon { name: "chevron"; size: 14; color: Theme.dim }
                    }
                }
                AppButton { kind: "soft"; compact: true; iconName: "folder"; text: qsTr("Open folder"); onClicked: backend.openFolder(backend.lessonId) }
            }
        }
    }

    // ------------------------------------------------------------------ menus
    LimitMenu { id: playerLimits }
    VideoLimitMenu { id: videoLimits; lesson: player.cur && player.cur.id ? player.cur : null }

    // A switch with a title and a line of explanation (the drawer's transfer controls)
    component ControlRow: AbstractButton {
        id: row
        property string iconName: ""
        property string title: ""
        property string note: ""
        property bool on: false            // the backend's state; a click asks the backend to change it
        Layout.fillWidth: true
        implicitHeight: rowCol.implicitHeight + 22
        hoverEnabled: true
        Accessible.name: title
        Accessible.role: Accessible.CheckBox
        Accessible.checked: on
        background: Rectangle {
            radius: 12
            color: row.hovered ? Theme.card2 : Theme.bg
            border.width: 1; border.color: Theme.line
        }
        // the button stretches contentItem over the whole row: anchor the row inside an Item, or the anchors are
        // ignored. The icon sits in the middle of the card, like the switch on the other side.
        contentItem: Item {
            RowLayout {
                spacing: 10
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 12 }
                Icon { Layout.alignment: Qt.AlignVCenter; name: row.iconName; size: 18; color: row.on ? Theme.accent : Theme.dim }
                ColumnLayout {
                    id: rowCol
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: row.title; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text }
                    Text {
                        Layout.fillWidth: true
                        text: row.note
                        wrapMode: Text.Wrap
                        font.family: Theme.font; font.pixelSize: 12; color: Theme.dim; lineHeight: 1.2
                    }
                }
                // the switch
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    width: 36; height: 20; radius: 10
                    color: row.on ? Theme.primary : Theme.track
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Rectangle {
                        width: 16; height: 16; radius: 8; y: 2
                        x: row.on ? parent.width - width - 2 : 2
                        color: "white"
                        Behavior on x { NumberAnimation { duration: 120 } }
                    }
                }
            }
        }
    }
    StyledMenu {
        id: speedMenu
        popupType: player.popupKind
        Repeater {
            model: [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
            StyledMenuItem {
                text: modelData === 1 ? qsTr("Normal") : modelData + "×"
                tickable: true
                ticked: Math.abs(video.speed - modelData) < 0.01
                onTriggered: video.speed = modelData
            }
        }
    }

    // Picture quality: upscaler + smooth motion
    property var picInfo: ({})
    // the upscalers only work while the picture is enlarged: a 2160p video in a 954p window is shrunk, and then
    // FSR, NIS and AI change nothing you can see (say so in the menu, or the rows look broken)
    readonly property real picScale: picInfo.videoH && picInfo.videoW
        ? Math.min(stage.width / picInfo.videoW, stage.height / picInfo.videoH) * Screen.devicePixelRatio : 0
    function openPicture() {
        picInfo = video.pictureInfo()
        player.openMenu(picMenu, picBtn)
    }
    // picture size (MpvVideo.fitMode): Z cycles them
    readonly property var sizes: ["fit", "crop", "fill", "stretch", "original"]
    function sizeName(m) {
        switch (m) {
        case "fit": return qsTr("Fit to screen")
        case "crop": return qsTr("Crop black bars")
        case "fill": return qsTr("Fill screen")
        case "stretch": return qsTr("Stretch")
        case "original": return qsTr("Original size")
        }
        return m
    }
    function sizeShort(m) {    // under the tiles: short
        switch (m) {
        case "fit": return qsTr("Fit")
        case "crop": return qsTr("Crop bars")
        case "fill": return qsTr("Fill")
        case "stretch": return qsTr("Stretch")
        case "original": return "1:1"
        }
        return m
    }
    function sizeIcon(m) {
        return ({ fit: "sizeFit", crop: "sizeCrop", fill: "sizeFill", stretch: "sizeStretch", original: "sizeOriginal" })[m] || "sizeFit"
    }
    function cycleSize() {
        backend.pictureSize = sizes[(sizes.indexOf(backend.pictureSize) + 1) % sizes.length]
        sizeToastTimer.restart()
    }
    function upscaleName(m) {
        switch (m) {
        case "standard": return qsTr("Standard")
        case "sharp": return qsTr("Sharp (high-quality scaler)")
        case "fsr": return qsTr("AMD FSR — crisp, light on the GPU")
        case "nis": return qsTr("NVIDIA Image Scaling")
        case "ai": return qsTr("AI super resolution — best for slides and text")
        }
        return m
    }
    StyledMenu {
        id: picMenu
        popupType: player.popupKind
        width: 360
        MenuHeader { text: qsTr("Picture size") + "  ·  " + player.sizeName(backend.pictureSize) }
        // one row of tiles (five menu rows made the menu taller than the window); Z cycles them too
        Item {
            width: 340; height: 62
            Row {
                anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                spacing: 4
                Repeater {
                    model: player.sizes
                    AbstractButton {
                        id: sizeTile
                        readonly property bool on: backend.pictureSize === modelData
                        width: 62; height: 56
                        hoverEnabled: true
                        Accessible.name: player.sizeName(modelData)
                        onClicked: backend.pictureSize = modelData
                        background: Rectangle {
                            radius: 9
                            color: sizeTile.on ? Theme.accentSoft : sizeTile.hovered ? Theme.hover : "transparent"
                            border.width: sizeTile.on ? 1 : 0
                            border.color: Qt.alpha(Theme.accent, 0.55)
                        }
                        contentItem: Item {
                            Column {
                                anchors.centerIn: parent
                                spacing: 5
                                Icon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    name: player.sizeIcon(modelData); size: 20
                                    color: sizeTile.on ? Theme.accent : Theme.dim
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: 58
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: player.sizeShort(modelData)
                                    font.family: Theme.font; font.pixelSize: 11
                                    font.weight: sizeTile.on ? Font.DemiBold : Font.Normal
                                    color: sizeTile.on ? Theme.text : Theme.dim
                                }
                            }
                        }
                    }
                }
            }
        }
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        MenuHeader { text: qsTr("Upscaling") }
        Repeater {
            model: ["standard", "sharp", "fsr", "nis", "ai"]
            StyledMenuItem {
                readonly property bool installed: backend.upscalers.indexOf(modelData) >= 0
                iconName: ({ standard: "screen", sharp: "upscale", fsr: "speed", nis: "settings", ai: "sparkle" })[modelData]
                text: player.upscaleName(modelData)
                tickable: true
                ticked: backend.upscale === modelData
                enabled: installed
                hint: installed ? "" : qsTr("not installed")
                onTriggered: backend.upscale = modelData
            }
        }
        Item {      // (a wrapper: a wrapped Text sizing itself by its own visibility loops on height)
            visible: player.picScale > 0 && player.picScale <= 1.0
            width: 340
            height: visible ? shrunkNote.implicitHeight : 0
            Text {
                id: shrunkNote
                width: parent.width
                leftPadding: 10; rightPadding: 10; topPadding: 2; bottomPadding: 6
                wrapMode: Text.Wrap
                font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
                lineHeight: 1.25
                text: qsTr("This video is shown smaller than it is, so upscaling has nothing to do here. It sharpens videos that are enlarged to fill the screen, like 720p or 1080p on a bigger screen.")
            }
        }
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        StyledMenuItem {
            iconName: "info"
            text: qsTr("Video info")
            hint: "V"
            tickable: true
            ticked: player.videoPanel
            onTriggered: player.videoPanel = !player.videoPanel
        }
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        MenuHeader { text: qsTr("HDR and RTX") }
        StyledMenuItem {
            iconName: "hdr"
            text: qsTr("HDR output")
            hint: "H"
            tickable: true
            ticked: backend.hdrOutput
            onTriggered: backend.hdrOutput = !backend.hdrOutput
        }
        StyledMenuItem {
            iconName: "chip"
            text: qsTr("RTX Video Super Resolution")
            hint: !video.rtxGpu ? qsTr("needs an RTX card") : !backend.hdrOutput ? qsTr("needs HDR") : ""
            tickable: true
            ticked: backend.rtxUpscale
            enabled: !!video.rtxGpu && backend.hdrOutput
            onTriggered: backend.rtxUpscale = !backend.rtxUpscale
        }
        StyledMenuItem {
            iconName: "hdrBoost"
            text: qsTr("RTX Video HDR")
            hint: !video.rtxGpu ? qsTr("needs an RTX card") : !backend.hdrOutput ? qsTr("needs HDR") : qsTr("SDR to HDR")
            tickable: true
            ticked: backend.rtxHdr
            enabled: !!video.rtxGpu && backend.hdrOutput
            onTriggered: backend.rtxHdr = !backend.rtxHdr
        }
        Text {
            width: 340
            leftPadding: 10; rightPadding: 10; topPadding: 4; bottomPadding: 6
            wrapMode: Text.Wrap
            font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
            lineHeight: 1.25
            text: qsTr("HDR output sends HDR videos to the screen in HDR. Turn on HDR in Windows display settings first. The RTX options need HDR output and an NVIDIA RTX graphics card.")
        }
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        StyledMenuItem {
            iconName: "sun"; text: qsTr("Adjust picture…")
            hint: effectsPanel.pictureEdited ? qsTr("Changed") : ""
            onTriggered: player.openEffects("picture")
        }
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        MenuHeader { text: qsTr("Motion") }
        StyledMenuItem {
            iconName: "motion"
            text: qsTr("Smooth motion")
            hint: player.picInfo.hz ? Math.round(player.picInfo.hz) + " Hz" : ""
            tickable: true
            ticked: backend.smoothMotion
            onTriggered: backend.smoothMotion = !backend.smoothMotion
        }
        Text {
            width: 340
            leftPadding: 10; rightPadding: 10; topPadding: 6; bottomPadding: 8
            wrapMode: Text.Wrap
            font.family: Theme.font; font.pixelSize: 11; color: Theme.faint
            lineHeight: 1.25
            text: (player.picInfo.videoH ? qsTr("Video %1p shown at %2p.").arg(player.picInfo.videoH).arg(Math.round(stage.height * Screen.devicePixelRatio)) + " " : "")
                  + qsTr("Smooth motion matches the video to your screen’s refresh rate and blends frames, so pans and scrolling look even. It does not invent new frames.")
        }
    }

    StyledMenu {
        id: subMenu
        popupType: player.popupKind
        width: 280
        StyledMenuItem {
            text: qsTr("Off")
            tickable: true
            ticked: player.selectedTrack("sub") === null
            onTriggered: video.setTrack("sub", false)
        }
        // Instantiator, not Repeater: tracks arrive after the menu is built, and a Repeater's late items
        // land in the wrong place (they showed up between "Audio earlier" and "Audio later")
        Instantiator {
            model: player.tracks("sub")
            delegate: StyledMenuItem {
                required property var modelData
                text: player.trackName(modelData)
                tickable: true
                ticked: modelData.selected
                onTriggered: video.setTrack("sub", modelData.id)
            }
            onObjectAdded: (index, object) => subMenu.insertItem(index + 1, object)     // after "Off"
            onObjectRemoved: (index, object) => subMenu.removeItem(object)
        }
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        StyledMenuItem { iconName: "plus"; text: qsTr("Add subtitle file…"); onTriggered: subDialog.open() }
        StyledMenuItem { iconName: "cc"; text: qsTr("Subtitle style…"); onTriggered: Qt.callLater(player.openEffects, "subs") }
        StyledMenuItem { iconName: "plus"; text: qsTr("Bigger text"); hint: "×" + backend.subStyle.size.toFixed(1); onTriggered: player.subSize(0.1) }
        StyledMenuItem { iconName: "close"; text: qsTr("Smaller text"); onTriggered: player.subSize(-0.1) }
        StyledMenuItem { iconName: "replay"; text: qsTr("Show earlier"); hint: (video.subDelay >= 0 ? "+" : "") + video.subDelay.toFixed(1) + " s"; onTriggered: video.subDelay = video.subDelay - 0.1 }
        StyledMenuItem { iconName: "forward"; text: qsTr("Show later"); onTriggered: video.subDelay = video.subDelay + 0.1 }
    }
    // Bigger / Smaller text: the subtitle style's size (kept, like the rest of the style)
    function subSize(step) {
        const s = Object.assign({}, backend.subStyle)
        s.size = Math.round(Math.max(0.5, Math.min(2.5, s.size + step)) * 100) / 100
        backend.subStyle = s
    }

    // The Audio menu, in a fixed order: Audio track · Sound (equalizer, volume, sync) · Auto volume · Sound output.
    // The tracks and the devices change while it plays, so Instantiators insert them right under their own header,
    // and only once the menu's own rows are in (a Repeater or addItem put rows in the wrong section).
    StyledMenu {
        id: audioMenu
        popupType: player.popupKind
        width: 360   // device names are long: "LG ULTRAGEAR+ (NVIDIA High Definition Audio)"
        property bool built: false
        Component.onCompleted: built = true
        function rowOf(item) {
            for (let i = 0; i < count; i++) if (itemAt(i) === item) return i
            return count - 1
        }

        MenuHeader { id: trackHead; text: qsTr("Audio track") }
        Instantiator {
            active: audioMenu.built
            model: player.tracks("audio")
            delegate: StyledMenuItem {
                required property var modelData
                text: player.trackName(modelData)
                tickable: true
                ticked: modelData.selected
                onTriggered: video.setTrack("audio", modelData.id)
            }
            onObjectAdded: (index, object) => audioMenu.insertItem(audioMenu.rowOf(trackHead) + 1 + index, object)
            onObjectRemoved: (index, object) => audioMenu.removeItem(object)
        }

        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        MenuHeader { text: qsTr("Sound") }
        StyledMenuItem {
            iconName: "audio"; text: qsTr("Equalizer…")
            hint: backend.eqOn ? effectsPanel.presetName(backend.eqPreset) : qsTr("Off")
            onTriggered: player.openEffects("sound")
        }
        StyledMenuItem {
            iconName: "vizWave"; text: qsTr("Sound space…")
            hint: backend.soundSpace ? effectsPanel.spaceName(backend.soundSpace) : qsTr("Off")
            onTriggered: player.openEffects("sound")
        }
        StyledMenuItem {
            iconName: "volume"; text: qsTr("Reset volume to 100%")
            hint: Math.round(video.volume) + "%"
            enabled: Math.round(video.volume) !== 100
            onTriggered: video.volume = 100
        }
        // audio sync: one row, − earlier / + later, instead of two menu rows that looked like actions
        Item {
            width: 348; height: 44
            RowLayout {
                anchors { fill: parent; leftMargin: 8; rightMargin: 6 }
                spacing: 6
                Icon { name: "replay"; size: 18; color: video.audioDelay !== 0 ? Theme.accent : Theme.dim; Layout.rightMargin: 4 }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Audio sync")
                    font.family: Theme.font; font.pixelSize: 13; color: Theme.text
                }
                AppButton {
                    kind: "soft"; compact: true; text: "−"; implicitWidth: 32; implicitHeight: 30
                    Accessible.name: qsTr("Audio earlier")
                    onClicked: video.audioDelay = Math.round((video.audioDelay - 0.1) * 10) / 10
                }
                Text {
                    Layout.preferredWidth: 58
                    horizontalAlignment: Text.AlignHCenter
                    text: (video.audioDelay > 0 ? "+" : video.audioDelay < 0 ? "−" : "") + Math.abs(video.audioDelay).toFixed(1) + " s"
                    font.family: Theme.mono; font.pixelSize: 12; color: video.audioDelay !== 0 ? Theme.accent : Theme.dim
                }
                AppButton {
                    kind: "soft"; compact: true; text: "+"; implicitWidth: 32; implicitHeight: 30
                    Accessible.name: qsTr("Audio later")
                    onClicked: video.audioDelay = Math.round((video.audioDelay + 0.1) * 10) / 10
                }
                AppButton {
                    kind: "ghost"; compact: true; iconName: "close"; implicitWidth: 30; implicitHeight: 30
                    opacity: video.audioDelay !== 0 ? 1 : 0; enabled: video.audioDelay !== 0
                    Accessible.name: qsTr("Reset")
                    onClicked: video.audioDelay = 0
                }
            }
        }

        // Auto volume (audio.py): the same loudness for every video, or night mode for speech you can follow
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        MenuHeader { text: qsTr("Auto volume") }
        StyledMenuItem {
            text: qsTr("Off")
            tickable: true; ticked: backend.autoVolume === "off"
            onTriggered: backend.autoVolume = "off"
        }
        StyledMenuItem {
            text: qsTr("Same level for every video"); hint: "−16 LUFS"
            tickable: true; ticked: backend.autoVolume === "even"
            onTriggered: backend.autoVolume = "even"
        }
        StyledMenuItem {
            text: qsTr("Night mode: clear speech"); hint: qsTr("Booms down")
            tickable: true; ticked: backend.autoVolume === "night"
            onTriggered: backend.autoVolume = "night"
        }

        // Sound output: which device plays the sound (speakers, headphones, the TV over HDMI, a USB DAC…).
        MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: Theme.line } }
        MenuHeader { id: outHead; text: qsTr("Sound output") }
        Instantiator {
            active: audioMenu.built
            model: video.audioDevices
            delegate: StyledMenuItem {
                required property var modelData
                readonly property bool unplugged: modelData.id === "auto" && video.audioDevice !== "auto"
                                                  && video.audioDeviceUsed === "auto"
                text: modelData.id === "auto" ? qsTr("System default") : modelData.name
                hint: unplugged ? qsTr("your pick is unplugged") : ""
                tickable: true
                ticked: video.audioDeviceUsed === modelData.id
                onTriggered: backend.audioDevice = modelData.id
            }
            onObjectAdded: (index, object) => audioMenu.insertItem(audioMenu.rowOf(outHead) + 1 + index, object)
            onObjectRemoved: (index, object) => audioMenu.removeItem(object)
        }
    }

    StyledMenu {
        id: moreMenu
        popupType: player.popupKind
        width: 280
        // the bar's buttons, when it is too narrow for them (controls.fitButtons): each opens its own menu
        component Folded: StyledMenuItem {
            visible: !controls.fitButtons
            height: visible ? implicitHeight : 0
        }
        Folded {
            iconName: "speed"; text: qsTr("Playback speed"); hint: video.speed + "×"
            enabled: !player.casting
            onTriggered: Qt.callLater(player.openMenu, speedMenu, speedBtn)
        }
        Folded {
            iconName: "sparkle"; text: qsTr("Picture quality"); hint: "U"
            enabled: !player.casting
            onTriggered: Qt.callLater(player.openPicture)
        }
        Folded {
            iconName: "cc"; text: qsTr("Subtitles"); hint: "S"
            enabled: !player.casting
            onTriggered: Qt.callLater(player.openMenu, subMenu, subBtn)
        }
        Folded {
            iconName: "audio"; text: qsTr("Audio")
            enabled: !player.casting
            onTriggered: Qt.callLater(player.openMenu, audioMenu, audioBtn)
        }
        Folded {
            visible: !controls.fitButtons && player.series
            iconName: "episodes"; text: qsTr("Episodes"); hint: "E"
            onTriggered: Qt.callLater(player.openEpisodes)
        }
        Folded {
            iconName: "tv"; text: qsTr("Cast to TV"); hint: "C"
            enabled: player.ready
            onTriggered: Qt.callLater(player.openCast)
        }
        MenuSeparator {
            visible: !controls.fitButtons
            height: visible ? implicitHeight : 0
            contentItem: Rectangle { implicitHeight: 1; color: Theme.line }
        }
        StyledMenuItem {
            iconName: "camera"; text: qsTr("Take a snapshot"); hint: "Shift+S"
            onTriggered: player.snapshot()
        }
        StyledMenuItem {
            iconName: "pin"; text: qsTr("Always on top"); hint: "Ctrl+T"
            tickable: true; ticked: backend.alwaysOnTop || player.pip
            enabled: !player.pip                // picture in picture is on top anyway
            onTriggered: backend.alwaysOnTop = !backend.alwaysOnTop
        }
        StyledMenuItem { iconName: "info"; text: player.cur.local ? qsTr("File details") : qsTr("Download details"); checkable: false; onTriggered: player.drawer = !player.drawer }
        StyledMenuItem { iconName: "folder"; text: qsTr("Open folder"); onTriggered: backend.openFolder(backend.lessonId) }
        StyledMenuItem { visible: !player.cur.local; height: visible ? implicitHeight : 0; iconName: "link"; text: qsTr("Copy magnet link"); onTriggered: backend.copyLink(backend.lessonId) }
        // what plays (this episode or track) at this second, as a link on this PC's Link address
        StyledMenuItem {
            objectName: "playerCopyShareLink"
            visible: deck.linkOn
            height: visible ? implicitHeight : 0
            iconName: "share"; text: qsTr("Copy share link")
            onTriggered: player.appWindow.copyShare(backend.lessonId, true, player.pos)
        }
    }

    // Cast to TV (design board "Cast to TV menu")
    Popup {
        id: castPopup
        popupType: player.popupKind
        parent: player
        width: 348
        y: controls.y - height - 8
        onAboutToShow: x = Math.min(player.width - width - 16,
                                    Math.max(16, castBtn.mapToItem(player, castBtn.width / 2, 0).x - width / 2))
        padding: 8
        background: Rectangle { radius: 16; color: Theme.pop; border.color: Theme.line }
        contentItem: Column {
            spacing: 2
            Item {
                width: parent.width; height: 34
                Text {
                    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                    text: qsTr("Cast to TV")
                    font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                }
                Row {
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    visible: caster.scanning
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "replay"; size: 13; stroke: 2.2; color: Theme.accent
                        RotationAnimator on rotation { from: 0; to: 360; duration: 900; loops: Animation.Infinite; running: castPopup.visible && caster.scanning }
                    }
                    Text { text: qsTr("Searching this Wi-Fi…"); font.family: Theme.font; font.pixelSize: 11; color: Theme.dim; anchors.verticalCenter: parent.verticalCenter }
                }
                AbstractButton {
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    visible: !caster.scanning
                    implicitHeight: 26; leftPadding: 8; rightPadding: 8
                    hoverEnabled: true
                    onClicked: caster.scan()
                    background: Rectangle { radius: 8; color: parent.hovered ? Theme.hover : "transparent" }
                    contentItem: Text { text: qsTr("Search again"); verticalAlignment: Text.AlignVCenter; font.family: Theme.font; font.pixelSize: 11; color: Theme.link }
                }
            }
            Text {
                visible: caster.devices.length === 0 && !caster.scanning
                width: parent.width
                leftPadding: 10; rightPadding: 10; topPadding: 6; bottomPadding: 6
                wrapMode: Text.Wrap
                text: qsTr("No TV found on this network.")
                font.family: Theme.font; font.pixelSize: 13; color: Theme.text
            }
            Repeater {
                model: caster.devices
                AbstractButton {
                    id: devRow
                    readonly property bool current: player.casting && caster.deviceName === modelData.name && caster.kind === modelData.kind
                    width: parent.width
                    implicitHeight: 52
                    hoverEnabled: true
                    onClicked: if (!current) player.startCast(modelData.id)
                    background: Rectangle { radius: 12; color: devRow.current ? Theme.hover : devRow.hovered ? Theme.hover : "transparent" }
                    contentItem: RowLayout {
                        spacing: 12
                        Rectangle {
                            Layout.leftMargin: 10
                            width: 36; height: 36; radius: 10; color: Theme.tile
                            Icon { anchors.centerIn: parent; name: "screen"; size: 20; color: devRow.current ? Theme.accent : Theme.text }
                        }
                        Column {
                            Layout.fillWidth: true
                            spacing: 1
                            Text { width: parent.width; text: modelData.name; elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: 14; font.weight: Font.Medium; color: Theme.text }
                            Text { width: parent.width; text: player.castNote(modelData); elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: 12; color: Theme.dim }
                        }
                        Text {
                            Layout.rightMargin: 10
                            visible: devRow.current
                            text: qsTr("Playing")
                            font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.accent
                        }
                    }
                }
            }
            AbstractButton {
                visible: player.casting
                width: parent.width - 8; x: 4
                implicitHeight: 40
                hoverEnabled: true
                onClicked: { castPopup.close(); player.stopCast() }
                background: Rectangle { radius: 10; color: parent.hovered ? Theme.hover : "transparent"; border.color: Theme.line }
                contentItem: Text {
                    text: qsTr("Stop casting · Play here")
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    font.family: Theme.font; font.pixelSize: 13; color: Theme.text
                }
            }
            Rectangle { width: parent.width - 8; x: 4; height: 1; color: Theme.line }
            Text {
                width: parent.width
                leftPadding: 10; rightPadding: 10; topPadding: 6
                wrapMode: Text.Wrap; lineHeight: 1.25
                text: qsTr("The TV must be on the same Wi-Fi as this computer. Skip anywhere on the TV and that part still loads first.")
                font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
            }
            Text {
                width: parent.width
                leftPadding: 10; rightPadding: 10; topPadding: 4; bottomPadding: 8
                wrapMode: Text.Wrap; lineHeight: 1.25
                textFormat: Text.StyledText
                text: qsTr("No TV found? Mirror your whole screen instead with <b>%1</b>.").arg(Qt.platform.os === "osx" ? qsTr("Screen Mirroring") : "Win+K")
                font.family: Theme.font; font.pixelSize: 12; color: Theme.dim
            }
        }
    }

    // Episodes (design board "Episodes")
    Popup {
        id: episodesPopup
        popupType: player.popupKind
        parent: player
        width: 400
        height: Math.min(epList.contentHeight + 112, player.height - 140)
        y: controls.y - height - 8
        onAboutToShow: {
            x = Math.min(player.width - width - 16,
                         Math.max(16, episodesBtn.mapToItem(player, episodesBtn.width / 2, 0).x - width / 2))
            const k = player.episodeList.findIndex(e => e.current)
            if (k >= 0) epList.positionViewAtIndex(k, ListView.Center)
        }
        padding: 8
        background: Rectangle { radius: 16; color: Theme.pop; border.color: Theme.line }
        Timer { interval: 1000; repeat: true; running: episodesPopup.visible; onTriggered: player.episodeList = backend.episodes(backend.lessonId) }
        contentItem: ColumnLayout {
            spacing: 4
            RowLayout {
                Layout.fillWidth: true; Layout.preferredHeight: 34
                Text {
                    Layout.leftMargin: 10
                    text: player.album ? qsTr("Tracks") : qsTr("Episodes")
                    font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                }
                Item { Layout.fillWidth: true }
                Text {
                    Layout.rightMargin: 10
                    text: (player.album ? qsTr("%1 of %2 played") : qsTr("%1 of %2 watched")).arg(player.cur.episodesWatched || 0).arg(player.cur.episodes || 0)
                    font.family: Theme.font; font.pixelSize: 11; color: Theme.dim
                }
            }
            ListView {
                id: epList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: episodeRows
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: epList.contentHeight > epList.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }
                delegate: AbstractButton {
                    id: epRow
                    required property int index
                    readonly property var modelData: player.episodeList[index] || ({})
                    width: epList.width - 10
                    implicitHeight: 54
                    hoverEnabled: true
                    onClicked: if (!modelData.current) player.playEpisode(modelData.index)
                    background: Rectangle { radius: 12; color: epRow.modelData.current || epRow.hovered ? Theme.hover : "transparent" }
                    contentItem: RowLayout {
                        spacing: 12
                        Rectangle {
                            Layout.leftMargin: 8
                            width: 34; height: 34; radius: 10
                            color: epRow.modelData.current ? Theme.accentSoft : Theme.tile
                            Text {
                                anchors.centerIn: parent
                                visible: !epRow.modelData.current
                                text: epRow.modelData.no
                                font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                                font.features: { "tnum": 1 }
                            }
                            Icon { anchors.centerIn: parent; visible: epRow.modelData.current; name: "play"; filled: true; size: 14; color: Theme.accent }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Text {
                                Layout.fillWidth: true
                                text: epRow.modelData.name
                                elide: Text.ElideMiddle
                                font.family: Theme.font; font.pixelSize: 13; font.weight: epRow.modelData.current ? Font.DemiBold : Font.Normal
                                color: epRow.modelData.current ? Theme.accent : Theme.text
                            }
                            // watch progress
                            Rectangle {
                                Layout.fillWidth: true
                                height: 3; radius: 2; color: Theme.track
                                visible: epRow.modelData.duration > 0 && !epRow.modelData.watched
                                Rectangle {
                                    height: parent.height; radius: 2; color: Theme.accent
                                    width: parent.width * Math.min(1, epRow.modelData.position / Math.max(1, epRow.modelData.duration))
                                }
                            }
                        }
                        Text {
                            Layout.rightMargin: 8
                            text: epRow.modelData.current ? qsTr("Playing")
                                : epRow.modelData.watched ? (player.album ? qsTr("Played") : qsTr("Watched"))
                                : epRow.modelData.progress >= 1 ? qsTr("Downloaded")
                                : epRow.modelData.progress > 0 ? Math.floor(epRow.modelData.progress * 100) + "%"
                                : Theme.bytes(epRow.modelData.size)
                            font.family: Theme.font; font.pixelSize: 12; font.features: { "tnum": 1 }
                            color: epRow.modelData.current ? Theme.accent : epRow.modelData.watched || epRow.modelData.progress >= 1 ? Theme.green : Theme.dim
                        }
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                leftPadding: 10; rightPadding: 10; topPadding: 4; bottomPadding: 4
                wrapMode: Text.Wrap
                text: player.album ? qsTr("Only the track you play and the next one download. Tick others in Details and files to get them too.")
                             : qsTr("Only the episode you watch and the next one download. Tick others in Details and files to get them too.")
                font.family: Theme.font; font.pixelSize: 11; color: Theme.dim; lineHeight: 1.2
            }
        }
    }

    // Pictures/P2P Stream Play/<what is playing> 00-12-34.png (snapshots.py): an episode by its SxxEyy title
    function snapshot() {
        const show = cur.title || cur.name || ""
        const path = backend.snapshotPath(series && !album ? (cur.videoTitle || show) : show, video.position)
        if (path && video.screenshot(path)) toastSnap.text = qsTr("Snapshot saved to Pictures.")
    }
    property alias toastSnapText: toastSnap.text
    Text { id: toastSnap; visible: false; onTextChanged: if (text) { backend.toast("info", text); text = "" } }

    FileDialog {
        id: subDialog
        title: qsTr("Add subtitle file")
        nameFilters: [qsTr("Subtitles (*.srt *.vtt *.ass *.ssa)")]
        onAccepted: video.addSubtitle(selectedFile.toString())
    }

    // ------------------------------------------------------------------ behaviour
    Timer { id: hideTimer; interval: 2500; onTriggered: if (player.full && !video.paused) player.controlsShown = false }
    Timer { interval: 5000; running: player.ready; repeat: true; onTriggered: backend.savePosition(player.pos, player.dur) }
    onFullChanged: poke()

    Shortcut { sequence: "Space"; enabled: player.keysOn && (!pinField.activeFocus); onActivated: { player.poke(); player.togglePlay() } }
    Shortcut { sequence: "K"; enabled: player.keysOn && (!pinField.activeFocus); onActivated: player.togglePlay() }
    Shortcut { sequence: "Left"; enabled: player.keysOn && (!pinField.activeFocus); onActivated: { player.poke(); player.seekBy(-10) } }
    Shortcut { sequence: "Right"; enabled: player.keysOn && (!pinField.activeFocus); onActivated: { player.poke(); player.seekBy(10) } }
    Shortcut { sequence: "C"; enabled: player.keysOn && (!pinField.activeFocus); onActivated: if (player.ready) player.openCast() }
    Shortcut { enabled: player.keysOn; sequence: "Up"; onActivated: video.volume = Math.min(200, video.volume + 5) }
    Shortcut { enabled: player.keysOn; sequence: "Down"; onActivated: video.volume = Math.max(0, video.volume - 5) }
    Shortcut { enabled: player.keysOn; sequence: "M"; onActivated: video.muted = !video.muted }
    Shortcut { enabled: player.keysOn; sequence: "F"; onActivated: if (!player.pip) player.toggleFull() }
    Shortcut { sequence: "Ctrl+P"; enabled: player.keysOn && (player.ready && !player.casting); onActivated: player.togglePip() }
    Shortcut { enabled: player.keysOn; sequence: "Esc"; onActivated: if (player.pip) player.togglePip(); else if (player.full) player.appWindow.showNormal(); else if (player.drawer) player.drawer = false; else if (player.effectsOpen) player.effectsOpen = false; else if (player.tracksOpen) player.tracksOpen = false; else if (player.queueOpen) player.queueOpen = false }
    Shortcut { enabled: player.keysOn; sequence: "["; onActivated: video.speed = Math.max(0.25, video.speed - 0.25) }
    Shortcut { enabled: player.keysOn; sequence: "]"; onActivated: video.speed = Math.min(4, video.speed + 0.25) }
    Shortcut { enabled: player.keysOn; sequence: "S"; onActivated: player.openMenu(subMenu, subBtn) }
    Shortcut { enabled: player.keysOn; sequence: "Shift+S"; onActivated: player.snapshot() }
    Shortcut { enabled: player.keysOn; sequence: "I"; onActivated: player.drawer = !player.drawer }
    Shortcut { sequence: "N"; enabled: player.keysOn && ((player.series || player.queued) && !pinField.activeFocus); onActivated: if (player.canNext) player.step(1) }
    Shortcut { sequence: "P"; enabled: player.keysOn && ((player.series || player.queued) && !pinField.activeFocus); onActivated: if (player.canPrev) player.step(-1) }
    Shortcut { sequence: "E"; enabled: player.keysOn && (player.series && !pinField.activeFocus); onActivated: player.openEpisodes() }
    Shortcut { enabled: player.keysOn; sequence: "U"; onActivated: player.openPicture() }
    Shortcut { sequence: "V"; enabled: player.keysOn && (!pinField.activeFocus); onActivated: player.videoPanel = !player.videoPanel }
    Shortcut { sequence: "Z"; enabled: player.keysOn && (!pinField.activeFocus); onActivated: player.cycleSize() }
    Shortcut { sequence: "H"; enabled: player.keysOn && (!pinField.activeFocus); onActivated: backend.hdrOutput = !backend.hdrOutput }
    Shortcut { enabled: player.keysOn; sequences: [StandardKey.Back]; onActivated: player.leave() }
    Shortcut { sequence: "B"; enabled: player.keysOn && (!pinField.activeFocus); onActivated: backend.playerSidebar = !backend.playerSidebar }
    Shortcut { enabled: player.keysOn; sequence: "Ctrl+E"; onActivated: player.openEffects("sound") }

    // ------------------------------------------------------------------ parts
    component CtrlButton: AbstractButton {
        id: cb
        property string iconName: ""
        property string label: ""
        property string tip: ""
        property bool on: false
        property bool wide: false
        implicitHeight: 40
        implicitWidth: wide ? Math.max(48, lbl.implicitWidth + 20) : 40
        hoverEnabled: true
        Accessible.name: tip
        background: Rectangle {
            radius: 10
            color: cb.on ? (player.full ? Qt.rgba(1, 1, 1, 0.16) : Theme.accentSoft)
                 : cb.hovered ? (player.full ? Qt.rgba(1, 1, 1, 0.1) : Theme.hover) : "transparent"
        }
        contentItem: Item {
            Icon {
                anchors.centerIn: parent
                visible: cb.iconName !== ""
                name: cb.iconName
                size: 21
                color: cb.on ? (player.full ? "white" : Theme.accent) : controls.ink
            }
            Text {
                id: lbl
                anchors.centerIn: parent
                anchors.verticalCenterOffset: cb.iconName ? 1 : 0
                visible: cb.label !== ""
                text: cb.label
                font.family: cb.iconName ? Theme.font : Theme.mono
                font.pixelSize: cb.iconName ? 7.5 : 13
                font.weight: Font.Bold
                color: controls.ink
            }
        }
    }

    // a round button over the video in picture in picture
    component PipButton: AbstractButton {
        id: pb
        property string iconName: ""
        property string tip: ""
        property bool big: false
        implicitWidth: big ? 46 : 32; implicitHeight: implicitWidth
        hoverEnabled: true
        opacity: enabled ? 1 : 0.4
        Accessible.name: tip
        background: Rectangle { radius: width / 2; color: pb.big ? Qt.rgba(1, 1, 1, pb.hovered ? 0.3 : 0.2) : (pb.hovered ? Qt.rgba(1, 1, 1, 0.18) : "transparent") }
        contentItem: Item { Icon { anchors.centerIn: parent; name: pb.iconName; size: pb.big ? 22 : 17; color: "white"; filled: pb.iconName === "play" || pb.iconName === "pauseFill" } }
    }

    component MenuHeader: Text {
        leftPadding: 10; topPadding: 8; bottomPadding: 4
        font.family: Theme.font; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.3
        color: Theme.faint
    }

    component Stat: Rectangle {
        property string label
        property string value
        Layout.fillWidth: true
        implicitHeight: 58
        radius: 12
        color: Theme.bg
        Column {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter; leftMargin: 12 }
            spacing: 3
            Text { text: label; font.family: Theme.font; font.pixelSize: 11; color: Theme.dim }
            Text { text: value; font.family: Theme.mono; font.pixelSize: 15; color: Theme.text }
        }
    }

    component Legend: Row {
        property color swatch
        property string text
        spacing: 5
        Rectangle { width: 10; height: 10; radius: 2; color: swatch; anchors.verticalCenter: parent.verticalCenter }
        Text { text: parent.text; font.family: Theme.font; font.pixelSize: 11; color: Theme.dim }
    }
}
