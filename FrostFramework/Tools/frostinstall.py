#!/usr/bin/env python3

import os
import sys
import json
import uuid
import base64
import shutil
import hashlib
import tempfile
import argparse
import subprocess
from pathlib import Path

sys.dont_write_bytecode = True

import repository_config
import struct
import zlib
import frostarchive

OVERLAY = {
    'common_001.dat':'7776d9de70eb82c8f0569608f74de65307553153ae041a6ef707a3821c6be69c',
    'common_001.idx':'dff2a277df6d904170765014c50a09436fc85ddfb350face977d2e84d7daa10b',
}


def bootstrap(resources):

    dat, index = frostarchive.read_index(resources/'common.idx')
    key = frostarchive.murmur2(b'scripts/gamemain.lua')
    entries = index.get(key, [])
    require(len(entries)==1, 'Missing or ambiguous GameMain.lua')
    original = frostarchive.read_script(dat,entries[0])
    require(hashlib.sha256(original).hexdigest()=='4b54d96889c23b25aa1d75238a7425c53ced2ac8054179be76ba612bca070b54',
            'Unsupported GameMain.lua')
    body = original + b'\ngLua:ExecuteFile("FrostFramework/Bootstrap/entry", "project");\n'
    encoder = zlib.compressobj(6,zlib.DEFLATED,-15)
    data = bytes.fromhex('1f8b08000000000000ff') + encoder.compress(body) + encoder.flush()
    data += struct.pack('<II',zlib.crc32(body),len(body))
    idx = struct.pack('<3sQIQQQB',b'\x00\x02\x01',1,key,len(data),len(body),0,1)
    pair = {'common_001.dat':data,'common_001.idx':idx}
    require(zlib.decompress(data,31)==body and
            {k:hashlib.sha256(v).hexdigest() for k,v in pair.items()}==OVERLAY,
            'Local bootstrap verification failed')
    return pair


def verify_overlay(repo, partial=False):
    for name,expected in OVERLAY.items():
        path=repo/name
        if partial and not exists(path):continue
        require(regular(path) and path.stat().st_nlink==1 and digest(path)==expected,
                'Local bootstrap changed · '+name)


def write_overlay(repo,pair):
    for name,data in pair.items():
        with tempfile.NamedTemporaryFile(dir=repo,delete=False) as file:
            tmp=Path(file.name)
            try:
                file.write(data)
                file.flush()
                os.fchmod(file.fileno(),0o644)
                os.fsync(file.fileno())
                os.link(tmp,repo/name)
            finally:
                tmp.unlink(missing_ok=True)
    verify_overlay(repo)


VERSION = "0.1.0"


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def digest(path):
    h = hashlib.sha256()

    with path.open("rb") as file:
        for block in iter(
            lambda: file.read(4 * 1024 * 1024),
            b""
        ):
            h.update(block)

    return h.hexdigest()


def exists(path):
    return os.path.lexists(path)


def regular(path):
    return path.is_file() and not path.is_symlink()


def directory(path):
    return path.is_dir() and not path.is_symlink()


def atomic_config(path, data):
    require(
        regular(path),
        "Unsafe configuration destination"
    )

    fd, temporary = tempfile.mkstemp(
        prefix=".frostconfig-",
        dir=path.parent
    )

    os.close(fd)

    tmp = Path(temporary)

    try:
        shutil.copy2(path, tmp)
        tmp.write_bytes(data)
        os.replace(tmp, path)
    finally:
        if exists(tmp):
            tmp.unlink()


def link_value(path):
    if not exists(path):
        return None

    require(
        path.is_symlink(),
        f"Not a symbolic link: {path}"
    )

    return os.readlink(path)


def replace_link(path, destination):
    current = link_value(path)

    if current == destination:
        return

    if destination is None:
        if current is not None:
            path.unlink()
        return

    tmp = path.with_name(
        ".ff-link-" + uuid.uuid4().hex
    )

    try:
        tmp.symlink_to(destination)
        os.replace(tmp, path)
    finally:
        if tmp.is_symlink():
            tmp.unlink()


def encode(data):
    return base64.b64encode(data).decode("ascii")


def decode(data):
    return base64.b64decode(data, validate=True)


def check_game_closed():
    result = subprocess.run(
        ["/usr/bin/pgrep", "-x", "Frostpunk"],
        capture_output=True
    )

    require(
        result.returncode == 1,
        "Close Frostpunk before continuing"
    )


def verify_game(fw, app):
    compatibility = json.loads(
        (fw / "Tools/Compatibility.json").read_text()
    )

    for relative, expected in compatibility["files"].items():
        path = app / relative

        require(
            regular(path),
            f"Missing or unsafe game file: {relative}"
        )

        require(
            digest(path) == expected,
            f"Incompatible game file: {relative}"
        )

        print("GAME VERIFIED:", relative)


def resource_plan(resources, repo, *, clean):
    managed = {}

    for source in sorted(resources.iterdir()):
        name = source.name

        if name == ".DS_Store":
            continue

        destination = repo / name

        require(
            not clean or not exists(destination),
            f"Repository collision: {name}"
        )

        if name == "common.idx":
            managed[name] = {
                "type": "file",
                "sha256": digest(source)
            }
        else:
            managed[name] = {
                "type": "symlink",
                "target": str(source)
            }

    return managed


def verify_pending(fw, app, support, state):
    repo = fw / "Repository"
    cfg = support / "config.bin"
    require(state["version"] == VERSION and state["framework"] == str(fw)
            and state["app"] == str(app) and state["support"] == str(support)
            and directory(repo) and directory(support) and regular(cfg)
            and cfg.read_bytes() == decode(state["installed_config"])
            and repository_config.repository(cfg.read_bytes())[0] == str(repo) + "/"
            and link_value(support / "FrostFramework") == state["installed_link"] == str(fw),
            "Pending installation settings changed. Files preserved.")
    verify_overlay(repo)
    expected = resource_plan(app / "Contents/Resources", repo, clean=False)
    require(expected == state["managed"], "Pending resource inventory changed.")
    for name, item in expected.items():
        path = repo / name
        if item["type"] == "file":
            require(regular(path) and digest(path) == item["sha256"], "Resource changed " + name)
        else:
            require(link_value(path) == item["target"], "Resource link changed " + name)


def install(fw, app, support):
    fw = fw.resolve()
    app = app.resolve()
    support = support.resolve()

    repo = fw / "Repository"
    runtime = fw / "Runtime"
    resources = app / "Contents/Resources"

    cfg = support / "config.bin"
    project = support / "FrostFramework"
    journal = runtime / "InstallState.json"

    for path in (repo, runtime, support, resources):
        require(
            directory(path),
            f"Unsafe or missing directory: {path}"
        )

    require(
        not exists(journal),
        "Installation already exists or requires recovery"
    )

    require(
        regular(cfg),
        "Original config.bin is missing or unsafe"
    )

    previous_link = link_value(project)

    verify_game(fw, app)

    require(not any(p.name!='.DS_Store' for p in repo.iterdir()),
            'Repository is not empty. Files preserved.')
    pair = bootstrap(resources)

    for name in ("pending.flag", "autostart.flag"):
        require(
            not exists(fw / "Bridge" / name),
            f"Unexpected Bridge signal: {name}"
        )

    original = cfg.read_bytes()

    target = str(repo) + "/"
    field, _ = repository_config.repository(original)


    previous_raw, previous_target = original, previous_link
    require(previous_link in (None, str(fw)), 'The 11 bit link points to a different framework.')
    require(field in ("", target), 'Repository points to another installation.')
    if previous_link == str(fw):
        previous_link = None
    original = repository_config.replace(previous_raw, field, "")
    installed = repository_config.replace(original, "", target)

    managed = resource_plan(resources, repo, clean=True)

    state = {
        "version": VERSION,
        "framework": str(fw),
        "app": str(app),
        "support": str(support),
        "original_config": encode(original),
        "before_install": encode(previous_raw), "before_link": previous_target,
        "installed_config": encode(installed),
        "previous_link": previous_link,
        "installed_link": str(fw),
        "generated": OVERLAY,
        "managed": managed
    }


    with journal.open("x", encoding="utf-8") as file:
        os.chmod(journal, 0o600)
        json.dump(state, file, indent=2, sort_keys=True)
        file.write("\n")
        file.flush()
        os.fsync(file.fileno())

    print("RECOVERY JOURNAL CREATED")

    try:
        write_overlay(repo,pair)
        for name, record in managed.items():
            destination = repo / name

            if record["type"] == "file":
                shutil.copy2(
                    resources / name,
                    destination
                )

                require(
                    digest(destination) == record["sha256"],
                    "Index copy verification failed"
                )

            else:
                destination.symlink_to(record["target"])

        require(cfg.read_bytes()==previous_raw and link_value(project)==previous_target,
                'Settings changed during installation.')
        replace_link(project, str(fw))
        if previous_raw != installed:
            atomic_config(cfg, installed)

        require(
            cfg.read_bytes() == installed,
            "Installed configuration mismatch"
        )

        require(
            link_value(project) == str(fw),
            "Project link mismatch"
        )

    except BaseException:
        print(
            "INSTALLATION INTERRUPTED: "
            "recovery journal retained"
        )
        raise

    print("MANAGED RESOURCES:", len(managed))
    print("PROJECT LINK VERIFIED")
    print("CONFIGURATION VERIFIED")
    print("FROSTFRAMEWORK INSTALLATION: PASSED")


def uninstall(fw, app, support, rollback=False):
    fw = fw.resolve()
    app = app.resolve()
    support = support.resolve()

    repo = fw / "Repository"
    runtime = fw / "Runtime"
    cfg = support / "config.bin"
    project = support / "FrostFramework"
    journal = runtime / "InstallState.json"

    for path in (repo, runtime, support):
        require(
            directory(path),
            f"Unsafe directory: {path}"
        )

    require(
        regular(journal),
        "No installation recovery journal"
    )

    state = json.loads(journal.read_text())

    require(
        state["framework"] == str(fw)
        and state["app"] == str(app)
        and state["support"] == str(support),
        "Installation paths have changed"
    )

    original = decode(state["original_config"])
    installed = decode(state["installed_config"])

    require(
        regular(cfg),
        "Configuration file missing or unsafe"
    )

    current = cfg.read_bytes()

    target = str(repo) + "/"
    field, _ = repository_config.repository(current)
    require(field in ("",target), 'Repository belongs to another installation. Settings preserved.')
    if rollback:
        require(current in (original, installed, decode(state["before_install"])), 'Settings changed.')
        original = decode(state["before_install"])
        state["previous_link"] = state["before_link"]
    else:
        original = repository_config.replace(current,field,"")

    current_link = link_value(project)

    require(
        current_link in (
            state["previous_link"],
            state["installed_link"]
        ),
        "Project link changed externally"
    )


    require(state.get('generated',OVERLAY)==OVERLAY,'Unknown bootstrap profile')
    verify_overlay(repo,partial=True)

    for name, record in state["managed"].items():

        require(
            Path(name).name == name
            and name not in (
                ".", "..",
                "common_001.idx",
                "common_001.dat"
            ),
            "Unsafe managed resource name"
        )

        path = repo / name

        if not exists(path):
            continue

        if record["type"] == "file":
            require(
                regular(path)
                and digest(path) == record["sha256"],
                f"Managed file changed: {name}"
            )

        elif record["type"] == "symlink":
            require(
                path.is_symlink()
                and os.readlink(path) == record["target"],
                f"Managed link changed: {name}"
            )

        else:
            raise RuntimeError("Unknown resource type")

    require(cfg.read_bytes()==current and link_value(project)==current_link,
            'Change detected during removal.')
    if current != original:
        atomic_config(cfg, original)

    replace_link(
        project,
        state["previous_link"]
    )

    for name in [*state["managed"], *OVERLAY]:
        path = repo / name

        if exists(path):
            path.unlink()

    require(
        cfg.read_bytes() == original,
        "Original configuration restoration failed"
    )

    require(
        link_value(project) == state["previous_link"],
        "Original link restoration failed"
    )


    archived = runtime / (
        "Uninstalled-" + uuid.uuid4().hex + ".json"
    )

    os.replace(journal, archived)

    print("ORIGINAL CONFIGURATION RESTORED")
    print("ORIGINAL PROJECT LINK RESTORED")
    print("MANAGED RESOURCES REMOVED")
    print("RECOVERY BACKUP:", archived)
    print("FROSTFRAMEWORK UNINSTALLATION: PASSED")


