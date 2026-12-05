"""PyInstaller entry point (the package itself runs with `python -m p2pstream`)."""
import sys

from p2pstream.app import main

sys.exit(main())
