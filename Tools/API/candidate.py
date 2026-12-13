#!/usr/bin/env python3
"""Print a review copy of the API index from a local build's machine inventory."""
import argparse
from pathlib import Path
import re
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from API import inventory
from ProfileDossier.report import file, read, require


def render(name):
    require(re.fullmatch(r"\.build/[\w-]+\.api\.json", name), "expected .build/NAME.api.json")
    entries = read(file(name))["declarations"]
    require(isinstance(entries, list) and entries, "empty API inventory")
    return inventory.markdown(entries)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inventory")
    args = parser.parse_args()
    try:
        sys.stdout.write(render(args.inventory))
    except (ValueError, TypeError, KeyError, OSError) as error:
        parser.error(str(error))
