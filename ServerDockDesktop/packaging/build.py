#!/usr/bin/env python3
"""Build portable ServerDock bundles and Debian packages without installing them."""

import argparse
import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tarfile
import tempfile
import time
import zipfile


DESKTOP = Path(__file__).resolve().parents[1]
ROOT = DESKTOP.parent
UI = DESKTOP / "frontend"
PACKAGING = DESKTOP / "packaging"
ICON = ROOT / "docs/media/icon.png"
VERSION = json.loads((UI / "package.json").read_text("utf8"))["version"]
NPM = "npm.cmd" if os.name == "nt" else "npm"
WINRES = "github.com/tc-hib/go-winres@v0.3.3"
APP_ID = "io.github.elovria.ServerDock"
# Keep identical artifacts for repeated builds of the same source snapshot.
EPOCH = max(315532800, int(os.environ.get("SOURCE_DATE_EPOCH", str(int(time.time())))))


def output(command, cwd=DESKTOP, env=None):
    return subprocess.check_output(command, cwd=cwd, env=env, text=True, encoding="utf8").strip()


def notices(env, tags):
    """Collect licenses for modules actually linked into this target."""
    sections = []

    def add(title, folder):
        files = sorted(f for f in folder.iterdir() if f.is_file() and
                       f.name.upper().split(".")[0] in {"LICENSE", "COPYING", "NOTICE"})
        if not files:
            raise RuntimeError(f"Missing license for {title}")
        texts = [f.read_text("utf8") for f in files]
        sections.append("\n".join((title, "-" * len(title), *texts)))

    go_root = Path(output(["go", "env", "GOROOT"]))
    # Homebrew places Go's LICENSE next to libexec.
    if not (go_root / "LICENSE").is_file() and go_root.name == "libexec":
        go_root = go_root.parent
    add("Go " + output(["go", "env", "GOVERSION"]), go_root)
    modules = output([
        "go", "list", "-mod=readonly", "-deps", "-tags", tags, "-f",
        "{{with .Module}}{{if not .Main}}{{.Path}} {{.Version}}|{{.Dir}}{{end}}{{end}}",
        ".", "./cmd/serverdock",
    ], env=env)
    for module in sorted(set(modules.splitlines())):
        if module:
            name, directory = module.split("|", 1)
            add(name, Path(directory))

    lock = json.loads((UI / "package-lock.json").read_text("utf8"))
    for path, pkg in sorted(lock["packages"].items()):
        if path and not pkg.get("dev") and not pkg.get("optional"):
            add(path.removeprefix("node_modules/") + " " + pkg["version"], UI / path)
    return "\n\n".join(sections).encode()


def tarball(files):
    """Use fixed timestamps, uid, gid and permissions on any build host."""
    buf = io.BytesIO()
    with tarfile.open(mode="w", fileobj=buf, format=tarfile.USTAR_FORMAT) as archive:
        parents = set()
        for name in files:
            parent = Path(name).parent
            while str(parent) != ".":
                parents.add(("./" if name.startswith("./") else "") + parent.as_posix())
                parent = parent.parent
        for directory in sorted(parents):
            entry = tarfile.TarInfo(directory + "/")
            entry.type = tarfile.DIRTYPE
            entry.mode = 0o755
            entry.mtime = EPOCH
            entry.uname = entry.gname = "root"
            archive.addfile(entry)
        for name, (body, mode) in sorted(files.items()):
            entry = tarfile.TarInfo(name)
            entry.size = len(body)
            entry.mtime = EPOCH
            entry.mode = mode
            entry.uname = entry.gname = "root"
            archive.addfile(entry, io.BytesIO(body))
    return gzip.compress(buf.getvalue(), compresslevel=9, mtime=EPOCH)


def debian(arch, gui, cli, licenses, instructions):
    files = {
        "./usr/bin/serverdock": (cli, 0o755),
        "./usr/lib/serverdock/ServerDock": (gui, 0o755),
        f"./usr/share/applications/{APP_ID}.desktop": ((PACKAGING / "serverdock.desktop").read_bytes(), 0o644),
        f"./usr/share/icons/hicolor/256x256/apps/{APP_ID}.png": (ICON.read_bytes(), 0o644),
        "./usr/share/doc/serverdock/copyright": (licenses, 0o644),
        "./usr/share/doc/serverdock/README": (instructions, 0o644),
        "./usr/share/doc/serverdock/ubuntu-24.04.apparmor": (
            (PACKAGING / "ubuntu-24.04.apparmor").read_bytes(), 0o644
        ),
    }
    size = sum((len(body) + 1023) // 1024 for body, _ in files.values())
    control = f"""Package: serverdock
Version: {VERSION.replace('-', '~', 1)}
Architecture: {arch}
Section: net
Priority: optional
Maintainer: elovria <elovria@users.noreply.github.com>
Homepage: https://github.com/elovria/serverdock
Installed-Size: {size}
Depends: libc6, libgtk-4-1, libwebkitgtk-6.0-4, libx11-6
Suggests: gnome-keyring
Description: Linux server monitor with SSH terminal, SFTP and JSON CLI
 Monitor CPU, memory and network usage, manage SSH sessions and transfer
 individual files. No additional monitoring daemon is required on the host.
"""
    # Debian's ar container needs no maintainer scripts or elevated build tools.
    package = bytearray(b"!<arch>\n")
    for name, body in (
        ("debian-binary", b"2.0\n"),
        ("control.tar.gz", tarball({"./control": (control.encode(), 0o644)})),
        ("data.tar.gz", tarball(files)),
    ):
        package.extend(f"{name:<16}{EPOCH:<12}{0:<6}{0:<6}{'100644':<8}{len(body):<10}`\n".encode())
        package.extend(body)
        if len(body) % 2:
            package.extend(b"\n")
    return bytes(package)


def portable(files, windows):
    entries = {"ServerDock/" + name: item for name, item in files.items()}
    if not windows:
        return tarball(entries)
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for name, (contents, _) in sorted(entries.items()):
            info = zipfile.ZipInfo(name, time.gmtime(EPOCH)[:6])
            info.create_system = 0
            archive.writestr(info, contents, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    return buf.getvalue()


def build(target, arch, path):
    windows = target == "windows"
    suffix = ".exe" if windows else ""
    tags = "production" if windows else "production,purego"
    env = {**os.environ, "CGO_ENABLED": "0", "GOOS": target, "GOARCH": arch, "GOWORK": "off"}
    flags = ["go", "build", "-mod=readonly", "-trimpath", "-buildvcs=false", "-tags", tags]
    ldflags = "-s -w" + (" -H=windowsgui" if windows else "")
    gui = path / ("ServerDock" + suffix)
    cli = path / "bin" / ("serverdock" + suffix)
    cli.parent.mkdir()
    # Stage just the sources and embedded files. Generated resources stay out of
    # the working tree. The Windows GUI and console must have separate folders.
    for file in ("go.mod", "go.sum", "main.go", "desktop.go", "terminal.go"):
        shutil.copyfile(DESKTOP / file, path / file)
    for folder in ("cmd", "internal", "frontend/dist"):
        shutil.copytree(DESKTOP / folder, path / folder)
    if windows:
        numeric = ".".join(re.findall(r"\d+", VERSION)[:4])
        subprocess.run([
            "go", "run", WINRES, "simply", "--arch", arch, "--manifest", "gui",
            "--icon", str(ICON), "--product-name", "ServerDock", "--file-description", "ServerDock",
            "--original-filename", gui.name, "--file-version", numeric, "--product-version", numeric,
        ], cwd=path, check=True)
    subprocess.run([*flags, "-ldflags", ldflags, "-o", str(gui), "."], cwd=path, env=env, check=True)
    subprocess.run([*flags, "-ldflags", "-s -w", "-o", str(cli), "./cmd/serverdock"],
                   cwd=path, env=env, check=True)
    licenses = notices(env, tags)
    text = (PACKAGING / ("windows.txt" if windows else "linux.txt")).read_text("utf8")
    instructions = text.replace("@VERSION@", VERSION).encode("utf-8-sig" if windows else "utf8")
    files = {
        gui.name: (gui.read_bytes(), 0o755),
        "bin/" + cli.name: (cli.read_bytes(), 0o755),
        "README.txt": (instructions, 0o644),
        "THIRD-PARTY-NOTICES.txt": (licenses, 0o644),
    }
    yield "zip" if windows else "tar.gz", portable(files, windows)
    if not windows:
        yield "deb", debian(arch, gui.read_bytes(), cli.read_bytes(), licenses, instructions)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", choices=["windows", "linux", "all"], default="all")
    parser.add_argument("--arch", choices=["amd64", "arm64", "all"], default="all")
    parser.add_argument("--out", type=Path, default=ROOT / "outputs" / VERSION)
    parser.add_argument("--reuse-ui", action="store_true", help="Use an existing frontend/dist build")
    args = parser.parse_args()
    if f'const Version = "{VERSION}"' not in (DESKTOP / "internal/core/profiles.go").read_text("utf8"):
        parser.error("The Go and frontend versions must match")
    if not args.reuse_ui:
        for cmd in (["ci", "--no-audit", "--no-fund"], ["test"], ["run", "build"]):
            subprocess.run([NPM, *cmd], cwd=UI, check=True)
    args.out.mkdir(parents=True, exist_ok=True)
    hashes = []
    scratch = ROOT / "work" / "desktop-build.noindex"
    scratch.mkdir(parents=True, exist_ok=True)
    for system in ("windows", "linux"):
        for arch in ("amd64", "arm64"):
            if args.platform not in (system, "all") or args.arch not in (arch, "all"):
                continue
            label = "x64" if arch == "amd64" else arch
            with tempfile.TemporaryDirectory(dir=scratch) as folder:
                for ext, data in build(system, arch, Path(folder)):
                    name = f"ServerDock-{VERSION}-{system}-{label}.{ext}"
                    (args.out / name).write_bytes(data)
                    entry = hashlib.sha256(data).hexdigest() + "  " + name
                    hashes.append(entry)
                    print(entry, flush=True)
    (args.out / "SHA256SUMS.txt").write_text("\n".join(sorted(hashes)) + "\n", encoding="ascii")


if __name__ == "__main__":
    if "SOURCE_DATE_EPOCH" not in os.environ and (ROOT / ".git").exists():
        EPOCH = int(output(["git", "log", "-1", "--format=%ct", "--", "."]))
    main()
