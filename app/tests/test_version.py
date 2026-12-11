"""Windows, Android and iOS carry one version and one build number (tools/version.py)."""
import os
import re
import sys

import pytest

from p2pstream import BUILD, __version__, build_number

TOOLS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tools")
sys.path.insert(0, TOOLS)
import version  # noqa: E402


def test_build_number_comes_from_the_version_and_only_goes_up():
    assert build_number("1.19.0") == 11900 and build_number("1.19.12") == 11912 and build_number("2.0.0") == 20000
    assert build_number("1.99.99") < build_number("2.0.0") and build_number("1.9.9") < build_number("1.10.0")
    assert BUILD == build_number(__version__)
    with pytest.raises(ValueError):
        build_number("1.100.0")


def test_every_platform_has_the_same_version():
    assert version.stale() == [], "run: python tools/version.py --sync"
    pub = open(version.PUBSPEC, encoding="utf-8").read()
    assert re.search(rf"^version: {re.escape(__version__)}\+{BUILD}$", pub, re.M)
    info = open(version.VERSION_INFO, encoding="utf-8").read()
    assert f"filevers={tuple(map(int, __version__.split('.'))) + (BUILD,)}" in info
    assert f"const int kAppBuild = {BUILD};" in open(version.DART, encoding="utf-8").read()
    assert f"export const BUILD = {BUILD};" in open(version.LINK_JS, encoding="utf-8").read()
