#!/usr/bin/env python3
"""Fetch only the pinned CEF binary SDK. Never configure, compile or launch."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import urllib.parse
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
# Marker inside a distribution with H.264, HEVC and AAC decoded by macOS (scripts/build_cef.py writes it).
MARKER = "ikago-codecs.json"


def common_root():
    """The main checkout, also from a worktree: the private build is shared by all of them."""
    common = subprocess.run(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"], cwd=ROOT,
                            capture_output=True, text=True, check=True).stdout.strip()
    return Path(common).parent


def install_private(lock, target):
    """Installs the private system-decoder CEF when it is for the pinned Chromium. False means the public download
    follows; the private build itself is never changed or deleted."""
    folder = common_root() / ".cef/private"
    record = folder / "cef-private.json"
    if not record.exists():
        return False
    source = folder / "distribution"
    private = json.loads(record.read_text())
    if private.get("chromium_version") != lock["chromium_version"]:
        print(f"Warning: the private CEF is for Chromium {private.get('chromium_version')}, but Ikago pins "
              f"{lock['chromium_version']}. The stock CEF is used, which has no H.264 or AAC. "
              "Run python3 scripts/build_cef.py to build the pinned one.")
        return False
    if not (source / MARKER).exists():
        print(f"Warning: {source} has no {MARKER}, so the stock CEF is used (no H.264 or AAC).")
        return False
    # A copy of the record, stamped with when it was written, says which build the installed folder is.
    stamp = f"{record.read_text()}{record.stat().st_mtime_ns}"
    if (target / "ikago-private-stamp").exists() and (target / "ikago-private-stamp").read_text() == stamp:
        print(f"Private CEF (system decoders) already installed: {target}")
        return True
    staged = target.with_name("distribution.private")
    shutil.rmtree(staged, ignore_errors=True)
    shutil.copytree(source, staged, symlinks=True)
    (staged / "ikago-private-stamp").write_text(stamp)
    shutil.rmtree(target, ignore_errors=True)
    staged.rename(target)
    print(f"Installed the private CEF (H.264, HEVC and AAC through macOS): {target}")
    return True


def fetch():
    lock = json.loads((ROOT / "CEF/cef-lock.json").read_text())
    cache = ROOT / ".cef"
    cache.mkdir(exist_ok=True)
    target = cache / "distribution"
    if install_private(lock, target):
        return
    if target.exists():
        header = (target / "include/cef_version.h").read_text()
        if f'#define CEF_VERSION "{lock["cef_version"]}"' in header:
            print(f"Pinned CEF SDK already present: {target}")
            return
        print("The pinned CEF changed; the old SDK is replaced once the new one is verified.")
    with tempfile.TemporaryDirectory(prefix="fetch-", dir=cache) as temporary:
        stage = Path(temporary)
        archive = stage / "cef.tar.bz2"
        url = "https://cef-builds.spotifycdn.com/" + urllib.parse.quote(lock["archive"])
        sha1, sha256, size = hashlib.sha1(), hashlib.sha256(), 0
        # The auto updater leaves a download here. It's checked like any other.
        cached = cache / lock["archive"]
        opened = cached.open("rb") if cached.exists() else urllib.request.urlopen(url, timeout=60)
        with opened as source, archive.open("wb") as output:
            while chunk := source.read(1024 * 1024):
                size += len(chunk)
                if size > lock["size"]:
                    raise SystemExit("CEF download exceeds pinned size.")
                sha1.update(chunk)
                sha256.update(chunk)
                output.write(chunk)
        if (size, sha1.hexdigest(), sha256.hexdigest()) != (lock["size"], lock["sha1"], lock["sha256"]):
            raise SystemExit("CEF checksum mismatch; SDK was not installed.")
        with tarfile.open(archive) as bundle:
            expected = lock["archive"].removesuffix(".tar.bz2")
            if any(Path(item.name).parts[0] != expected for item in bundle.getmembers()):
                raise SystemExit("Unexpected CEF archive root.")
            bundle.extractall(stage, filter="data")
        if target.exists():
            shutil.rmtree(target)
        shutil.move(str(stage / expected), target)
        cached.unlink(missing_ok=True)
    print(f"Verified and installed CEF SDK: {target}")


if __name__ == "__main__":
    fetch()
