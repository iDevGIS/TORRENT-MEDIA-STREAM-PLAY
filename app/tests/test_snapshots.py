from p2pstream import snapshots


def test_snapshots_are_named_after_the_video_and_the_moment(tmp_path):
    assert snapshots.stamp(754.9) == "00-12-34"
    assert snapshots.stamp(3 * 3600 + 5) == "03-00-05"
    assert snapshots.stamp(-1) == "00-00-00"
    # Windows can't take these characters, reserved names or a trailing dot
    assert snapshots.clean_title('Who? Me: "Part 1/2".') == "Who Me Part 1 2"
    assert snapshots.clean_title("con") == "Snapshot"
    assert snapshots.clean_title("") == "Snapshot"
    assert len(snapshots.clean_title("x" * 300)) == snapshots.TITLE_MAX

    folder = tmp_path / "Pictures" / "P2P Stream Play"   # made on the first snapshot
    first = snapshots.file_path("Sintel", 754, str(folder))
    assert first == str(folder / "Sintel 00-12-34.png")
    open(first, "wb").close()
    second = snapshots.file_path("Sintel", 754, str(folder))
    assert second == str(folder / "Sintel 00-12-34 (2).png")
    open(second, "wb").close()
    assert snapshots.file_path("Sintel", 754, str(folder)).endswith("Sintel 00-12-34 (3).png")
    assert snapshots.file_path("Show S01E02", 65, str(folder)).endswith("Show S01E02 00-01-05.png")
