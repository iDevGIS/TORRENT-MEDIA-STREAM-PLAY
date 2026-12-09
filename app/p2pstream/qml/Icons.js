.pragma library
// Stroke icons on a 24x24 grid, same set as the design canvas.
function O(cx, cy, r) {
    return "M" + (cx + r) + " " + cy + "a" + r + " " + r + " 0 1 1 " + (-2 * r) + " 0a" + r + " " + r + " 0 1 1 " + (2 * r) + " 0"
}

var paths = {
    // TMSP Deck (Phones page): the same paths as DESIGN/project/Phones.dc.html
    phone: "M7 2.5h10a1.5 1.5 0 0 1 1.5 1.5v16a1.5 1.5 0 0 1-1.5 1.5H7A1.5 1.5 0 0 1 5.5 20V4A1.5 1.5 0 0 1 7 2.5zM10.5 18.5h3",
    tablet: "M5 2.5h14a1.5 1.5 0 0 1 1.5 1.5v16a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5 0 0 1 3.5 20V4A1.5 1.5 0 0 1 5 2.5zM10.5 18.5h3",
    eye: "M2 12s3.6-6.5 10-6.5S22 12 22 12s-3.6 6.5-10 6.5S2 12 2 12zM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z",
    remote: "M4 7h9M17 7h3M4 17h3M11 17h9M15 4.5v5M9 14.5v5",
    block: O(12, 12, 9) + "M5.6 5.6l12.8 12.8",
    // a phone by its system, our own marks (no system logos or mascots): android = a phone with a punch-hole camera,
    // iphone = a phone with its Dynamic Island. The tile colour (mint / lavender) tells them apart at a glance too.
    android: "M7.5 2.5h9a2 2 0 0 1 2 2v15a2 2 0 0 1-2 2h-9a2 2 0 0 1-2-2v-15a2 2 0 0 1 2-2zM12 5.4h.01M10 18.6h4",
    iphone: "M8 2.5h8a2 2 0 0 1 2 2v15a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2v-15a2 2 0 0 1 2-2zM10.6 5.3h2.8",
    qr: "M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h2v2h-2zM18 14h2v2h-2zM14 18h2v2h-2zM18 18h2v2h-2z",
    // line version of the app icon's centre (qml/logo.svg): three peers around a play button
    logo: "M7.6 4.6 20.2 12 7.6 19.4Z" + O(7.6, 4.6, 1.6) + O(20.2, 12, 1.6) + O(7.6, 19.4, 1.6) + "M10.6 9.4 14.6 12 10.6 14.6Z",
    library: "M4 4h6v7H4zM14 4h6v4h-6zM14 12h6v8h-6zM4 15h6v5H4z",
    down: "M12 4v11M7.5 10.5 12 15l4.5-4.5M5 19.5h14",
    up: "M12 20V9M7.5 13.5 12 9l4.5 4.5M5 4.5h14",
    share: "M12 15V4M7.5 8.5 12 4l4.5 4.5M5 14v4a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-4",
    done: O(12, 12, 9) + "M8 12.5l2.7 2.7L16 9.8",
    pause: "M9 6v12M15 6v12",
    publish: "M4 5h16a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1zM12 14V8M9.5 10.5 12 8l2.5 2.5M8 21h8",
    settings: "M4 7h9M17 7h3M4 17h3M11 17h9" + O(15, 7, 2) + O(9, 17, 2),
    users: O(9, 8, 3.5) + "M2.5 20a6.5 6.5 0 0 1 13 0M16 4.6a3.5 3.5 0 0 1 0 6.8M18.5 14a5 5 0 0 1 3 6",
    link: "M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7",
    file: "M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8zM14 3v5h5M12 18v-6M9.5 14.5 12 12l2.5 2.5",
    arrow: "M5 12h14M13 6l6 6-6 6",
    back: "M19 12H5M11 6l-6 6 6 6",
    tv: "M3 8V6.5A2.5 2.5 0 0 1 5.5 4h13A2.5 2.5 0 0 1 21 6.5v11a2.5 2.5 0 0 1-2.5 2.5H14M3 12a8 8 0 0 1 8 8M3 16a4 4 0 0 1 4 4M3.5 19.5h.01",
    screen: "M4.5 4.5h15a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-15a2 2 0 0 1-2-2v-9a2 2 0 0 1 2-2zM8 21h8M12 17.5V21",
    recent: "M3.5 12a8.5 8.5 0 1 0 2.8-6.3L3.5 8.3M3.5 4v4.3h4.3M12 7.5V12l3 2",
    alert: O(12, 12, 9) + "M12 7.5v5.5M12 16.5h.01",
    info: O(12, 12, 9) + "M12 11v5.5M12 7.5h.01",
    globe: O(12, 12, 9) + "M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18",
    folder: "M3 7a2 2 0 0 1 2-2h4l2 2.5h8a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z",
    trash: "M4 7h16M9.5 7V4.5h5V7M6.5 7l1 12.5h9l1-12.5M10 11v5M14 11v5",
    more: O(5.5, 12, 1.2) + O(12, 12, 1.2) + O(18.5, 12, 1.2),
    sun: O(12, 12, 4) + "M12 2.5v2M12 19.5v2M2.5 12h2M19.5 12h2M5.3 5.3l1.4 1.4M17.3 17.3l1.4 1.4M5.3 18.7l1.4-1.4M17.3 6.7l1.4-1.4",
    moon: "M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5z",
    replay: "M3.5 12a8.5 8.5 0 1 0 2.8-6.3L3.5 8.3M3.5 4v4.3h4.3",
    forward: "M20.5 12a8.5 8.5 0 1 1-2.8-6.3l2.8 2.6M20.5 4v4.3h-4.3",
    volume: "M4 9.5h3.5L12 5.5v13l-4.5-4H4zM15.5 9a4 4 0 0 1 0 6M18 6.5a7.5 7.5 0 0 1 0 11",
    volumeLow: "M4 9.5h3.5L12 5.5v13l-4.5-4H4zM15.5 9a4 4 0 0 1 0 6",
    mute: "M4 9.5h3.5L12 5.5v13l-4.5-4H4zM16 9.5l5 5M21 9.5l-5 5",
    cc: "M4 6h16a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1zM10.5 10.2a2.3 2.3 0 1 0 0 3.6M17 10.2a2.3 2.3 0 1 0 0 3.6",
    audio: "M9 18V6l11-2v12" + O(6, 18, 3) + O(17, 16, 3),
    speed: "M4.5 16.5a8 8 0 1 1 15 0M12 14l4-5",
    full: "M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5",
    exitFull: "M9 4v5H4M20 9h-5V4M15 20v-5h5M4 15h5v5",
    check: "M5 12.5l4.5 4.5L19 7",
    plus: "M12 5v14M5 12h14",
    // the Picture menu: upscaling, HDR and RTX
    upscale: "M4 14v6h6M4 20l6.5-6.5M20 10V4h-6M20 4l-6.5 6.5",
    chip: "M7 7h10v10H7zM10 10h4v4h-4zM9.5 3.5V7M14.5 3.5V7M9.5 17v3.5M14.5 17v3.5M3.5 9.5H7M3.5 14.5H7M17 9.5h3.5M17 14.5h3.5",
    hdr: O(12, 12, 8.5) + "M12 3.5v17M12 7h5.5M12 10.5h8M12 14h7.5M12 17.5h4.5",
    // picture size (Picture menu): a screen frame with the picture fitted, filled, stretched, 1:1, or the crop marks
    sizeFit: "M5 5.5h14a1.5 1.5 0 0 1 1.5 1.5v10a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5 0 0 1 3.5 17V7A1.5 1.5 0 0 1 5 5.5zM8 5.5v13M16 5.5v13",
    sizeFill: "M5 5.5h14a1.5 1.5 0 0 1 1.5 1.5v10a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5 0 0 1 3.5 17V7A1.5 1.5 0 0 1 5 5.5zM10 10 7 8M14 10l3-2M10 14l-3 2M14 14l3 2",
    sizeStretch: "M5 5.5h14a1.5 1.5 0 0 1 1.5 1.5v10a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5 0 0 1 3.5 17V7A1.5 1.5 0 0 1 5 5.5zM7.5 12h9M9.5 10l-2 2 2 2M14.5 10l2 2-2 2",
    sizeOriginal: "M5 5.5h14a1.5 1.5 0 0 1 1.5 1.5v10a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5 0 0 1 3.5 17V7A1.5 1.5 0 0 1 5 5.5zM9.5 9.5h5v5h-5z",
    sizeCrop: "M6.5 2.5v13a2 2 0 0 0 2 2h13M2.5 6.5h13a2 2 0 0 1 2 2v13",
    hdrBoost: O(12, 14.5, 3.5) + "M12 2.5v5M9.5 5 12 2.5 14.5 5M4.5 14.5h-1.5M21 14.5h-1.5M6.7 19.8l-1.1 1.1M17.3 19.8l1.1 1.1M6.7 9.2 5.6 8.1M17.3 9.2l1.1-1.1",
    // tray panel (design board 03)
    addVideo: O(12, 12, 9) + "M12 8v8M8 12h8",
    clipboard: "M9 3.5h6v3H9zM9 5H6.5a1 1 0 0 0-1 1v14a1 1 0 0 0 1 1h11a1 1 0 0 0 1-1V6a1 1 0 0 0-1-1H15M9 12h6M9 16h4",
    external: "M14 4h6v6M20 4l-8 8M18 14v4a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h4",
    help: O(12, 12, 9) + "M9.6 9.5a2.5 2.5 0 1 1 3.4 2.3c-.6.3-1 .8-1 1.5v.3M12 17h.01",
    exit: "M14 4h4a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-4M10 8l-4 4 4 4M6 12h10",
    close: "M6 6l12 12M18 6 6 18",
    chevron: "M9 6l6 6-6 6",
    camera: "M4 8a2 2 0 0 1 2-2h2l1.5-2h5L16 6h2a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z" + O(12, 12.5, 3.5),
    power: "M12 3v8M6.6 6.6a8 8 0 1 0 10.8 0",
    update: "M20 12a8 8 0 0 1-14.3 4.9M4 12a8 8 0 0 1 14.3-4.9M18.5 3v4.2h-4.2M5.5 21v-4.2h4.2",
    sparkle: "M12 3.5l1.9 4.9 4.9 1.9-4.9 1.9-1.9 4.9-1.9-4.9-4.9-1.9 4.9-1.9zM18.5 15.5l.8 2 2 .8-2 .8-.8 2-.8-2-2-.8 2-.8z",
    motion: "M3 8h9M3 12h13M3 16h9M15 6.5l5 5.5-5 5.5",
    play: "M7 4.5v15l12.5-7.5z",
    skipNext: "M5.5 5.5v13l10-6.5zM18.5 5.5v13",
    skipPrev: "M18.5 5.5v13l-10-6.5zM5.5 5.5v13",
    episodes: "M9 6h11M9 12h11M9 18h11M4.5 6h.01M4.5 12h.01M4.5 18h.01",
    sidebar: "M4 5h16a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1ZM9 5v14M5.5 9h1.5M5.5 12h1.5",
    heart: "M12 20s-7-4.4-7-10a4 4 0 0 1 7-2.6A4 4 0 0 1 19 10c0 5.6-7 10-7 10Z",
    code: "m8 7-5 5 5 5M16 7l5 5-5 5M14 4l-4 16",
    // GitHub's mark (draw with filled: true), for links to people's GitHub profiles
    github: "M12 .5a11.5 11.5 0 0 0-3.6 22.4c.6.1.8-.3.8-.6v-2c-3.2.7-3.9-1.5-3.9-1.5-.5-1.3-1.3-1.7-1.3-1.7-1-.7.1-.7.1-.7 1.2.1 1.8 1.2 1.8 1.2 1 1.8 2.8 1.3 3.5 1 .1-.8.4-1.3.7-1.6-2.6-.3-5.3-1.3-5.3-5.7 0-1.3.5-2.3 1.2-3.1-.1-.3-.5-1.5.1-3.2 0 0 1-.3 3.3 1.2a11.3 11.3 0 0 1 6 0C17.3 4.7 18.3 5 18.3 5c.7 1.7.2 2.9.1 3.2.8.8 1.2 1.8 1.2 3.1 0 4.4-2.7 5.4-5.3 5.7.4.4.8 1.1.8 2.2v3.2c0 .3.2.7.8.6A11.5 11.5 0 0 0 12 .5Z",
    pauseFill: "M6 5h4v14H6zM14 5h4v14h-4z",
    search: O(11, 11, 6.5) + "M16 16l4.5 4.5",
    // the Peers page's views: a map of linked nodes, a list
    graph: O(12, 12, 2.6) + O(5, 6, 2) + O(19, 5, 2) + O(5.5, 18.5, 2) + O(18.5, 18, 2) + "M6.7 7.2 9.9 10.4M17.3 6.2l-3.2 3.9M7.2 17.3l2.8-3.3M16.7 16.8l-2.8-3",
    cube: "M12 3 20 7.5v9L12 21l-8-4.5v-9ZM4 7.5l8 4.5 8-4.5M12 12v9",
    // a tracker: a mast sending out waves
    tracker: O(12, 10, 1.6) + "M12 12v9M9 21h6M8.4 6.4a5 5 0 0 0 0 7.2M15.6 6.4a5 5 0 0 1 0 7.2M5.5 3.5a9 9 0 0 0 0 13M18.5 3.5a9 9 0 0 1 0 13",
    target: O(12, 12, 7) + O(12, 12, 2) + "M12 2v3M12 19v3M2 12h3M19 12h3",
    list: "M9 6h11M9 12h11M9 18h11" + O(4.5, 6, 1) + O(4.5, 12, 1) + O(4.5, 18, 1),
    // the music visualizer's looks (MusicVisualizer.qml)
    vizBars: "M5 20v-7M9.5 20V6M14 20v-9M18.5 20V9M3 20h18",
    vizWave: "M3 12h2l1.5-4 2 9 2-12 2 14 2-10 2 6 1.5-3H21",
    vizSine: "M2 12c2.5-6 5-6 7.5 0s5 6 7.5 0 3.5-4 5-3",
    vizRing: O(12, 12, 4) + "M12 2.5v3M12 18.5v3M2.5 12h3M18.5 12h3M5.3 5.3l2.1 2.1M16.6 16.6l2.1 2.1M18.7 5.3l-2.1 2.1M7.4 16.6l-2.1 2.1",
    pip: "M21 11V6a1 1 0 0 0-1-1H4a1 1 0 0 0-1 1v12a1 1 0 0 0 1 1h7M13 14h8v6h-8z",
    pipExit: "M21 13v5a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1h7M14 10l7-7M15 3h6v6",
    vizTerrain: "M2 19l5-8 4 5 3-4 3 3 5-6M2 15l4-5 4 4 3-5 4 3 5-5"
}

function get(name) { return paths[name] || "" }
