import os
import sys

APP_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, APP_DIR)

from p2pstream.platform import prepare_libmpv  # noqa: E402

prepare_libmpv()
