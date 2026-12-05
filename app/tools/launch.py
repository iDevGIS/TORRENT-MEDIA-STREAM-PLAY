"""PyInstaller entry point (the package itself runs with `python -m p2pedu`)."""
import sys

from p2pedu.app import main

sys.exit(main())
