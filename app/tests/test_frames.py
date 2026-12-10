"""An episode's picture (frames.py): a frame a way into the file, past a dark opening, written by a second libmpv."""
import pytest

from p2pstream import frames


def _clip(path, black_until: float, duration: int = 20) -> str:
    """A test picture with the first `black_until` seconds painted black (a fade-in, a title card on black)."""
    import mpv
    p = mpv.MPV(o=str(path), of="matroska", ovc="libx264", ovcopts="preset=ultrafast", vo="lavc", ao="null",
                vf=f"lavfi=[drawbox=x=0:y=0:w=iw:h=ih:color=black:t=fill:enable='lt(t,{black_until})']",
                terminal=False)
    p.play(f"av://lavfi:testsrc2=size=1280x720:rate=24:duration={duration}")
    p.wait_for_playback(timeout=120)
    p.terminate()
    return str(path)


@pytest.fixture(scope="module")
def app():
    from PySide6.QtGui import QGuiApplication
    return QGuiApplication.instance() or QGuiApplication([])


def test_a_frame_past_the_dark_opening(tmp_path, app):
    src = _clip(tmp_path / "ep.mkv", black_until=8)         # 20 % and 35 % are black, 50 % is not
    out = tmp_path / "thumbs" / "0.jpg"
    out.parent.mkdir()
    assert frames.grab(src, str(out))
    assert not frames.dark(str(out))
    from PySide6.QtGui import QImage
    assert QImage(str(out)).width() == frames.WIDTH
    assert [p.name for p in out.parent.iterdir()] == ["0.jpg"]          # the work folder is gone


def test_a_dark_frame_rather_than_none(tmp_path, app):
    src = _clip(tmp_path / "night.mkv", black_until=99)
    out = tmp_path / "1.jpg"
    assert frames.grab(src, str(out)) and frames.dark(str(out))
    assert not frames.grab(str(tmp_path / "missing.mkv"), str(tmp_path / "2.jpg"))
    assert not (tmp_path / "2.jpg").exists()
