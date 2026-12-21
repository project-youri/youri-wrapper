#!/usr/bin/env python3
"""Turn a built driver zip into a release asset with a fixed name, and describe the build.

  finish_build.py finish --driver ID [--variant V] --zip FILE --upstream OWNER/REPO@REF
                         --upstream-version SHORT --patch-dir DIR --out DIR
  finish_build.py collect --out DIR

finish: writes DIR/youri-<driver>[-<variant>].zip (meta.json rewritten with our name and version)
        and DIR/youri-<driver>[-<variant>].build.json.
collect: writes DIR/BUILDINFO-<driver>.json and DIR/SHA256SUMS-<driver> for every driver found.

Fixed asset names never contain a date or a hash. The version lives in meta.json, BUILDINFO.json and
the manifest. Version string: <upstream short ref>+p<patch revision>; patch revision is the first 8 hex
digits of a hash over the applied patch names and contents, or 0 when none are applied.
"""
import argparse
import datetime
import hashlib
import json
import os
import sys
import zipfile
from pathlib import Path


def sha256_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def series_files(pd, variant):
    out = []
    names = [pd / "series"]
    if variant != "default":
        names.append(pd / "variants" / f"{variant}.series")
    for f in names:
        if not f.is_file():
            continue
        for raw in f.read_text(encoding="utf-8").splitlines():
            line = raw.split("#", 1)[0].strip()
            if line:
                out.append(pd / line)
    return out


def asset_name(driver, variant):
    return f"youri-{driver}.zip" if variant == "default" else f"youri-{driver}-{variant}.zip"


def finish(a):
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    patches = []
    rev = hashlib.sha256()
    for p in series_files(Path(a.patch_dir), a.variant):
        digest = sha256_file(p)
        patches.append({"name": p.name, "sha256": digest})
        rev.update(p.name.encode() + b"\0" + digest.encode() + b"\0")
    patch_rev = rev.hexdigest()[:8] if patches else "0"
    version = f"{a.upstream_version}+p{patch_rev}"
    asset = asset_name(a.driver, a.variant)
    title = a.driver if a.variant == "default" else f"{a.driver} {a.variant}"
    owner = a.upstream.split("@")[0].split("/")[0]

    dest = out / asset
    with zipfile.ZipFile(a.zip) as zin, zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED) as zout:
        meta = {"schemaVersion": 1}
        for item in zin.infolist():
            data = zin.read(item.filename)
            if item.filename == "meta.json":
                meta.update(json.loads(data))
                continue
            zout.writestr(item, data)
        meta.update({
            "name": f"Youri {title}",
            "description": f"{version}, built from {a.upstream}",
            "author": f"Youri build, based on {owner}",
            "packageVersion": version,
        })
        zout.writestr("meta.json", json.dumps(meta, indent=2) + "\n")

    info = {
        "driver": a.driver, "variant": a.variant, "asset": asset, "version": version,
        "upstream": a.upstream, "patches": patches, "sha256": sha256_file(dest),
        "built_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "run": os.environ.get("GITHUB_RUN_ID", ""),
    }
    (out / asset.replace(".zip", ".build.json")).write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")
    print(f"{asset} {version} {info['sha256']}")


def collect(a):
    out = Path(a.out)
    builds = [json.loads(p.read_text(encoding="utf-8")) for p in sorted(out.glob("*.build.json"))]
    if not builds:
        sys.exit("no *.build.json in " + str(out))
    for drv in sorted({b["driver"] for b in builds}):
        mine = [b for b in builds if b["driver"] == drv]
        (out / f"BUILDINFO-{drv}.json").write_text(json.dumps({"builds": mine}, indent=2) + "\n", encoding="utf-8")
        lines = [f"{b['sha256']}  {b['asset']}" for b in mine]
        (out / f"SHA256SUMS-{drv}").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"{len(builds)} build(s)")


def main():
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    f = sub.add_parser("finish")
    f.add_argument("--driver", required=True)
    f.add_argument("--variant", default="default")
    f.add_argument("--zip", required=True)
    f.add_argument("--upstream", required=True)
    f.add_argument("--upstream-version", required=True)
    f.add_argument("--patch-dir", required=True)
    f.add_argument("--out", required=True)
    c = sub.add_parser("collect")
    c.add_argument("--out", required=True)
    a = p.parse_args()
    finish(a) if a.cmd == "finish" else collect(a)


if __name__ == "__main__":
    main()
