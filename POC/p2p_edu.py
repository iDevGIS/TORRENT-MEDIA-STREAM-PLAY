"""
P2P Edu — serverless teaching-video distribution (prototype).

  ▶ Watch   : paste magnet / pick .torrent -> plays while downloading
  📤 Publish : pick a lesson video or folder -> .torrent + magnet, then share it

Run:  pythonw p2p_edu.py   (or double-click "P2P Edu.bat")
"""
import os
import queue
import threading
import tkinter as tk
from tkinter import ttk, filedialog, messagebox

try:
    import libtorrent as lt
    import p2p_core as core
except ImportError as e:
    tk.Tk().withdraw()
    messagebox.showerror("P2P Edu", f"{e}\n\nRun:  pip install libtorrent")
    raise SystemExit(1)

STATES = ["Queued", "Checking", "Fetching metadata", "Downloading",
          "Finished", "Seeding", "Allocating", "Checking resume"]
HOME = os.path.join(os.path.expanduser("~"), "Downloads", "p2p-edu")


def fmt_rate(b: float) -> str:
    for u in ("B/s", "kB/s", "MB/s", "GB/s"):
        if b < 1024:
            return f"{b:.1f} {u}"
        b /= 1024
    return f"{b:.1f} TB/s"


def fmt_size(b: float) -> str:
    for u in ("B", "KB", "MB", "GB", "TB"):
        if b < 1024:
            return f"{b:.1f} {u}"
        b /= 1024
    return f"{b:.1f} PB"


def state_of(s) -> str:
    if s.paused:
        return "Paused"
    return STATES[s.state] if s.state < len(STATES) else str(s.state)


class App:
    def __init__(self, root: tk.Tk):
        self.root = root
        self.ses = core.make_session()
        self.q: queue.Queue = queue.Queue()      # results from worker threads
        self.watch_h = None
        self.streamer = None
        self.launched = False
        self.seeds: dict[str, lt.torrent_handle] = {}   # tree iid -> handle

        root.title("P2P Edu — Watch & Share lessons")
        root.geometry("760x470")
        root.minsize(640, 420)
        nb = ttk.Notebook(root)
        nb.pack(fill="both", expand=True, padx=8, pady=8)
        self._build_watch(nb)
        self._build_publish(nb)
        self.err = ttk.Label(root, text="", foreground="#b00")
        self.err.pack(fill="x", padx=12, pady=(0, 6))
        root.protocol("WM_DELETE_WINDOW", self.on_close)
        self.tick()

    # ======================================================== Watch tab ===
    def _build_watch(self, nb):
        f = ttk.Frame(nb, padding=10)
        nb.add(f, text="  ▶ Watch  ")
        f.columnconfigure(1, weight=1)
        pad = {"padx": 6, "pady": 4}

        ttk.Label(f, text="Magnet / .torrent:").grid(row=0, column=0, sticky="w", **pad)
        self.w_src = tk.StringVar()
        ttk.Entry(f, textvariable=self.w_src).grid(row=0, column=1, sticky="ew", **pad)
        ttk.Button(f, text="Browse…", command=lambda: self._pick_file(self.w_src)).grid(row=0, column=2, **pad)

        ttk.Label(f, text="Save to:").grid(row=1, column=0, sticky="w", **pad)
        self.w_out = tk.StringVar(value=HOME)
        ttk.Entry(f, textvariable=self.w_out).grid(row=1, column=1, sticky="ew", **pad)
        ttk.Button(f, text="Browse…", command=lambda: self._pick_dir(self.w_out)).grid(row=1, column=2, **pad)

        opt = ttk.Frame(f)
        opt.grid(row=2, column=1, sticky="w", **pad)
        ttk.Label(opt, text="Player:").pack(side="left")
        self.w_player = tk.StringVar(value="auto")
        ttk.Combobox(opt, textvariable=self.w_player, values=["auto", "vlc", "browser"],
                     width=9, state="readonly").pack(side="left", padx=(4, 16))
        self.w_share = tk.BooleanVar(value=True)
        ttk.Checkbutton(opt, text="Keep sharing after download (help other students)",
                        variable=self.w_share).pack(side="left")

        b = ttk.Frame(f)
        b.grid(row=3, column=0, columnspan=3, sticky="ew", **pad)
        self.w_start = ttk.Button(b, text="▶ Watch now", command=self.watch_start)
        self.w_start.pack(side="left")
        self.w_open = ttk.Button(b, text="📺 Open player", command=self.watch_open, state="disabled")
        self.w_open.pack(side="left", padx=6)
        self.w_stop = ttk.Button(b, text="■ Stop", command=self.watch_stop, state="disabled")
        self.w_stop.pack(side="left")
        ttk.Button(b, text="📂 Folder", command=lambda: self._open_dir(self.w_out.get())).pack(side="right")

        self.w_name = ttk.Label(f, text="—", font=("Segoe UI", 10, "bold"))
        self.w_name.grid(row=4, column=0, columnspan=3, sticky="w", **pad)
        self.w_bar = ttk.Progressbar(f, maximum=100)
        self.w_bar.grid(row=5, column=0, columnspan=3, sticky="ew", **pad)
        self.w_stat = ttk.Label(f, text="Idle")
        self.w_stat.grid(row=6, column=0, columnspan=3, sticky="w", **pad)
        self.w_url = ttk.Label(f, text="", foreground="#666")
        self.w_url.grid(row=7, column=0, columnspan=3, sticky="w", **pad)

    def watch_start(self):
        src = self.w_src.get().strip().strip('"')
        if not src:
            messagebox.showwarning("P2P Edu", "Paste a magnet link or choose a .torrent file.")
            return
        try:
            self.watch_h = core.add_source(self.ses, src, self.w_out.get())
        except Exception as e:  # noqa: BLE001
            messagebox.showerror("P2P Edu", f"Could not start:\n{e}")
            return
        self.streamer = core.Streamer(self.watch_h, self.w_out.get())
        self.launched = False
        self.w_start.config(state="disabled")
        self.w_stop.config(state="normal")
        self.w_stat.config(text="Fetching metadata…")

    def watch_open(self):
        if self.streamer and self.streamer.url:
            used = core.open_player(self.streamer.url, self.w_player.get())
            self.w_url.config(text=f"Streaming at {self.streamer.url}/video  →  {used}")

    def watch_stop(self, msg: str = "Stopped"):
        if self.streamer:
            self.streamer.stop()
        if self.watch_h:
            self.ses.remove_torrent(self.watch_h)
        self.streamer = self.watch_h = None
        self.w_start.config(state="normal")
        self.w_open.config(state="disabled")
        self.w_stop.config(state="disabled")
        self.w_stat.config(text=msg)
        self.w_url.config(text="")

    def _tick_watch(self):
        h, st = self.watch_h, self.streamer
        if not h:
            return
        s = h.status()
        if not st.ready and s.has_metadata:
            st.setup()
            st.serve()
            self.w_name.config(text=st.name)
        if st.ready and not self.launched and st.head_ready():
            self.launched = True
            self.w_open.config(state="normal")
            self.watch_open()
        if st.ready:
            have = sum(1 for p in range(st.first, st.last + 1) if st._have(p))
            self.w_bar["value"] = have * 100 / (st.last - st.first + 1)
        buf = "buffering…" if st.ready and not self.launched else ("playing" if self.launched else "")
        self.w_stat.config(text=f"{s.progress*100:.1f}%  {fmt_size(s.total_wanted_done)} / "
                                f"{fmt_size(s.total_wanted)}   ↓ {fmt_rate(s.download_rate)}   "
                                f"↑ {fmt_rate(s.upload_rate)}   peers {s.num_peers}   "
                                f"[{state_of(s)}] {buf}")
        if s.is_seeding and not st.complete:
            st.complete = True
            if not self.w_share.get():
                h.pause()

    # ====================================================== Publish tab ===
    def _build_publish(self, nb):
        f = ttk.Frame(nb, padding=10)
        nb.add(f, text="  📤 Publish lesson  ")
        f.columnconfigure(1, weight=1)
        f.rowconfigure(6, weight=1)
        pad = {"padx": 6, "pady": 4}

        ttk.Label(f, text="Video / folder:").grid(row=0, column=0, sticky="w", **pad)
        self.p_src = tk.StringVar()
        ttk.Entry(f, textvariable=self.p_src).grid(row=0, column=1, sticky="ew", **pad)
        bb = ttk.Frame(f)
        bb.grid(row=0, column=2, **pad)
        ttk.Button(bb, text="File…", width=7, command=self._pick_video).pack(side="left")
        ttk.Button(bb, text="Folder…", width=7, command=lambda: self._pick_dir(self.p_src)).pack(side="left", padx=(4, 0))

        ttk.Label(f, text="Trackers:").grid(row=1, column=0, sticky="nw", **pad)
        self.p_trk = tk.Text(f, height=3, font=("Consolas", 9))
        self.p_trk.insert("1.0", "\n".join(core.DEFAULT_TRACKERS))
        self.p_trk.grid(row=1, column=1, columnspan=2, sticky="ew", **pad)

        ttk.Label(f, text="Web seed (opt):").grid(row=2, column=0, sticky="w", **pad)
        self.p_ws = tk.StringVar()
        ttk.Entry(f, textvariable=self.p_ws).grid(row=2, column=1, columnspan=2, sticky="ew", **pad)

        b = ttk.Frame(f)
        b.grid(row=3, column=0, columnspan=3, sticky="ew", **pad)
        self.p_go = ttk.Button(b, text="📤 Create torrent & share", command=self.publish)
        self.p_go.pack(side="left")
        ttk.Button(b, text="♻ Re-share existing .torrent…", command=self.reshare).pack(side="left", padx=6)
        self.p_stat = ttk.Label(b, text="")
        self.p_stat.pack(side="left", padx=6)

        ttk.Label(f, text="Magnet:").grid(row=4, column=0, sticky="w", **pad)
        self.p_mag = tk.StringVar()
        ttk.Entry(f, textvariable=self.p_mag, state="readonly").grid(row=4, column=1, sticky="ew", **pad)
        ttk.Button(f, text="Copy", command=self._copy_magnet).grid(row=4, column=2, **pad)

        ttk.Label(f, text="Sharing now:").grid(row=5, column=0, sticky="w", **pad)
        cols = ("state", "up", "peers", "uploaded")
        self.tree = ttk.Treeview(f, columns=cols, height=5)
        self.tree.heading("#0", text="Lesson")
        for c, w in zip(cols, (90, 90, 60, 90)):
            self.tree.heading(c, text=c.title())
            self.tree.column(c, width=w, anchor="e", stretch=False)
        self.tree.grid(row=6, column=0, columnspan=3, sticky="nsew", **pad)
        ttk.Button(f, text="Stop sharing selected", command=self._unshare).grid(row=7, column=2, sticky="e", **pad)

    def publish(self):
        src = self.p_src.get().strip().strip('"')
        if not src or not os.path.exists(src):
            messagebox.showwarning("P2P Edu", "Choose a lesson video file or folder.")
            return
        trackers = self.p_trk.get("1.0", "end").splitlines()
        ws = [self.p_ws.get()] if self.p_ws.get().strip() else []
        self.p_go.config(state="disabled")
        self.p_stat.config(text="Hashing… (big videos take a while)")

        def work():
            try:
                self.q.put(("published", src, core.create_torrent(src, trackers=trackers, web_seeds=ws)))
            except Exception as e:  # noqa: BLE001
                self.q.put(("error", str(e)))
        threading.Thread(target=work, daemon=True).start()

    def reshare(self):
        t = filedialog.askopenfilename(title="Choose .torrent", filetypes=[("Torrent", "*.torrent")])
        if not t:
            return
        d = filedialog.askdirectory(title="Folder that CONTAINS the lesson file/folder",
                                    initialdir=os.path.dirname(t))
        if not d:
            return
        try:
            ti = lt.torrent_info(t)
            self._add_seed(ti, d, lt.make_magnet_uri(ti))
        except Exception as e:  # noqa: BLE001
            messagebox.showerror("P2P Edu", str(e))

    def _add_seed(self, ti, save_path, magnet):
        h = core.seed(self.ses, ti, save_path)
        iid = self.tree.insert("", "end", text=ti.name(), values=("Checking", "", "", ""))
        self.seeds[iid] = h
        self.p_mag.set(magnet)

    def _unshare(self):
        for iid in self.tree.selection():
            self.ses.remove_torrent(self.seeds.pop(iid))
            self.tree.delete(iid)

    def _tick_publish(self):
        for iid, h in self.seeds.items():
            s = h.status()
            self.tree.item(iid, values=(state_of(s), fmt_rate(s.upload_rate),
                                        s.num_peers, fmt_size(s.all_time_upload)))

    # ========================================================== shared ===
    def tick(self):
        try:
            while True:
                msg = self.q.get_nowait()
                if msg[0] == "published":
                    src, (tpath, magnet, ti) = msg[1], msg[2]
                    self._add_seed(ti, os.path.dirname(os.path.abspath(src).rstrip("\\/")), magnet)
                    self.p_stat.config(text=f"✓ Saved {os.path.basename(tpath)} — send the magnet or .torrent to students")
                else:
                    self.p_stat.config(text="")
                    messagebox.showerror("P2P Edu", msg[1])
                self.p_go.config(state="normal")
        except queue.Empty:
            pass
        try:
            self._tick_watch()
            self._tick_publish()
            for a in self.ses.pop_alerts():
                if a.category() & lt.alert.category_t.error_notification:
                    self.err.config(text=a.message()[:140])
        except Exception as e:  # noqa: BLE001
            self.err.config(text=str(e)[:140])
        self.root.after(1000, self.tick)

    def _pick_file(self, var):
        p = filedialog.askopenfilename(filetypes=[("Torrent", "*.torrent"), ("All files", "*.*")])
        if p:
            var.set(p)

    def _pick_video(self):
        p = filedialog.askopenfilename(filetypes=[("Video", " ".join("*" + e for e in core.VIDEO_EXT)),
                                                  ("All files", "*.*")])
        if p:
            self.p_src.set(p)

    def _pick_dir(self, var):
        d = filedialog.askdirectory()
        if d:
            var.set(d)

    def _open_dir(self, d):
        os.makedirs(d, exist_ok=True)
        os.startfile(d)

    def _copy_magnet(self):
        self.root.clipboard_clear()
        self.root.clipboard_append(self.p_mag.get())

    def on_close(self):
        busy = self.watch_h or self.seeds
        if busy and not messagebox.askyesno("P2P Edu", "Sharing/streaming will stop. Quit?"):
            return
        if self.streamer:
            self.streamer.stop()
        self.root.destroy()


if __name__ == "__main__":
    root = tk.Tk()
    try:
        ttk.Style().theme_use("vista")
    except tk.TclError:
        pass
    App(root)
    root.mainloop()
