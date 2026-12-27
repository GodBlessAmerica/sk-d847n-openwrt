#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Copy the exact kernel modules and dependency closure, in load order."""
import pathlib
import re
import shutil
import subprocess
import sys


def normalize(name):
    return name.replace("-", "_")


def module_info(path, field):
    return subprocess.check_output(
        ["modinfo", "-F", field, str(path)], text=True
    ).strip()


def stage(kernel, dest):
    kernel, dest = pathlib.Path(kernel), pathlib.Path(dest)
    modules = {}
    for line in (kernel / "modules.order").read_text().splitlines():
        name = pathlib.Path(line).name
        # Recent kernels list .o rather than .ko.
        path = kernel / (line[:-2] + ".ko" if line.endswith(".o") else line)
        if not path.is_file() or path.suffix != ".ko":
            raise ValueError(f"Missing built module: {path}")
        key = normalize(path.stem)
        modules.setdefault(key, []).append(path)
    builtins = {normalize(pathlib.Path(p).stem) for p in
                (kernel / "modules.builtin").read_text().splitlines()}
    order, active, done = [], set(), set()

    def visit(name):
        name = normalize(name)
        if name in done or name in builtins:
            return
        if name in active or name not in modules:
            raise ValueError(f"Missing/cyclic dependency: {name}")
        active.add(name)
        if len(modules[name]) != 1:
            raise ValueError(f"Ambiguous module: {name}")
        path = modules[name][0]
        if normalize(module_info(path, "name")) != name:
            raise ValueError(f"Unexpected module name: {path}")
        for dep in module_info(path, "depends").split(","):
            if dep:
                visit(dep)
        active.remove(name)
        done.add(name)
        order.append((name, path))

    visit("mt7915e")
    if not {"mt76", "mt76_connac_lib", "mt7915e"} <= done:
        raise ValueError("Expected loadable mt76 driver stack not built")
    dest.mkdir(parents=True, exist_ok=True)
    for name, path in order:
        if not re.fullmatch(r"[a-zA-Z0-9_]+", name):
            raise ValueError(f"Unsafe module name: {name}")
        shutil.copyfile(path, dest / f"{name}.ko")
    (dest / "load-order").write_text("".join(f"{name}\n" for name, _ in order))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("Usage: stage-modules.py KERNEL_TREE DEST")
    stage(*sys.argv[1:])
