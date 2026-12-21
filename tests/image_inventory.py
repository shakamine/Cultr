"""Audit a local Cultr image from the repository root. Write a component list to stdout."""

import csv
from email.parser import Parser
import json
from pathlib import Path
import re
import subprocess
import sys
import tarfile
import tempfile


def system_packages(status):
    # A later upgrade or removal does not erase the earlier layer's binaries.
    for paragraph in status.strip().split("\n\n"):
        fields = Parser().parsestr(paragraph, headersonly=True)
        state = fields["Status"].split()[-1]
        if state == "not-installed":
            continue
        source, _, version = fields.get("Source", fields["Package"]).partition(" (")
        yield ("dpkg", state, fields["Package"], fields["Version"], source,
               version.rstrip(")") or fields["Version"], "")


def inventory(archive):
    manifests = json.load(archive.extractfile("manifest.json"))
    if len(manifests) != 1:
        raise ValueError("Save one platform and one image at a time")
    tracked = subprocess.check_output([
        "git", "ls-files", "-z", "--", "app.R", "LICENSE", "renv.lock",
        "scripts/library.R", "scripts/run.R", "scripts/upgrade-db.R", "scripts/check-db.R", "src",
    ]).decode().split("\0")
    expected = {"opt/cultr/" + path: Path(path) for path in tracked if path}
    seen = set()
    components = set()
    for layer in manifests[0]["Layers"]:
        with tarfile.open(fileobj=archive.extractfile(layer), mode="r|*") as files:
            for entry in files:
                name = entry.name.removeprefix("./")
                if entry.isdir():
                    continue
                if name.startswith("data/"):
                    raise ValueError(f"Unexpected data in image layer: {name}")
                if name.startswith("opt/cultr/"):
                    # chmod can repeat an unchanged file in a later layer.
                    path = expected.get(name)
                    if not path or not entry.isfile() or files.extractfile(entry).read() != path.read_bytes():
                        raise ValueError(f"Unexpected or changed application file: {name}")
                    seen.add(name)
                elif name == "var/lib/dpkg/status":
                    components.update(system_packages(files.extractfile(entry).read().decode()))
                elif re.fullmatch(r"(opt/cultr-library|usr/local/lib/R/(site-)?library)/[^/]+/DESCRIPTION", name):
                    fields = Parser().parsestr(files.extractfile(entry).read().decode(), headersonly=True)
                    pkg, version = fields["Package"], fields["Version"]
                    default = "bundled" if name.startswith("usr/local/lib/R/library/") else "additional"
                    components.add(("R", fields.get("Priority", default), pkg, version,
                                    pkg, version, " ".join(fields["License"].split())))
    if missing := expected.keys() - seen:
        raise ValueError(f"Missing application files: {sorted(missing)}")
    if {row[0] for row in components} != {"dpkg", "R"}:
        raise ValueError("Expected both dpkg and R package records")
    return sorted(components)


if __name__ == "__main__":
    image = sys.argv[1] if len(sys.argv) > 1 else "cultr:local"
    with tempfile.TemporaryDirectory() as directory:
        path = Path(directory) / "image.tar"
        subprocess.run(["docker", "image", "save", "-o", path, image], check=True)
        with tarfile.open(path) as archive:
            rows = inventory(archive)
    writer = csv.writer(sys.stdout, delimiter="\t", lineterminator="\n")
    writer.writerow(["type", "status", "package", "version", "source", "source_version", "declared_license"])
    writer.writerows(rows)
