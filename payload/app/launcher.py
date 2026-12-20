"""
ETL Pipeline - macOS launcher.

Runs the application's original Python 3.13 bytecode (taken unchanged from
WestPipeline.exe 1.2.3, in ./appcode) on a regular macOS Python 3.13, with a
few platform shims. The application's own code is not modified.

Data folder: ~/ETL Pipeline (override with the ETL_PIPELINE_HOME variable).
It has the same layout as the Windows install folder: config/, output/,
logs/, backup/, the two Excel templates and the batch_input files.

This file is also re-imported (as __mp_main__) by the worker processes that
the consolidation step starts, so it must do nothing at import time.
"""
import os
import sys

APP_DIR = os.path.dirname(os.path.abspath(__file__))
CODE_DIR = os.path.join(APP_DIR, "appcode")
SEED_DIR = os.path.join(APP_DIR, "seed")
PYC_MAGIC = b"\xf3\x0d\x0d\x0a"  # CPython 3.13

# Mirrors the Windows installer: its folders, its files, and its upgrade step
# (back up settings.json and the two templates to backup/<timestamp>/, then
# replace them). Queue files are only created when missing; cookies, the
# Google key, gui_prefs.json, output/ and logs/ are never touched.
SEED_DIRS = ("config", "output", "logs", "backup")
REPLACE_ON_UPGRADE = (
    "QUICKSTART.md",
    "assets/app_icon.ico",
    "assets/app_icon.png",
    "config/secrets.py.example",
    "config/settings.json",
    "POD 模版.xlsx",
    "UPS 模板.xlsx",
)
BACKUP_BEFORE_REPLACE = ("config/settings.json", "POD 模版.xlsx", "UPS 模板.xlsx")
ONLY_IF_MISSING = ("batch_input.west.txt", "batch_input.east.txt")


def data_root():
    raw = os.environ.get("ETL_PIPELINE_HOME") or "~/ETL Pipeline"
    return os.path.abspath(os.path.expanduser(raw))


def _local(base, rel):
    return os.path.join(base, *rel.split("/"))


def _read_text(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read().strip()
    except OSError:
        return None


def seed_data_root(root, now=None):
    """Create or upgrade the data folder. Returns a list of what was done."""
    import datetime
    import shutil

    done = []
    for d in SEED_DIRS:
        os.makedirs(os.path.join(root, d), exist_ok=True)

    new_version = _read_text(os.path.join(SEED_DIR, "VERSION"))
    old_version = _read_text(os.path.join(root, "VERSION"))
    upgrading = old_version is not None and old_version != new_version

    if upgrading:
        stamp = (now or datetime.datetime.now()).strftime("%Y-%m-%d_%H%M%S")
        backup_dir = os.path.join(root, "backup", stamp)
        for rel in BACKUP_BEFORE_REPLACE:
            src = _local(root, rel)
            if os.path.isfile(src):
                dst = os.path.join(backup_dir, os.path.basename(src))
                os.makedirs(backup_dir, exist_ok=True)
                shutil.copy2(src, dst)
                done.append("backed up " + rel)

    for rel in REPLACE_ON_UPGRADE:
        dst = _local(root, rel)
        if upgrading or not os.path.exists(dst):
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(_local(SEED_DIR, rel), dst)
            done.append("installed " + rel)

    for rel in ONLY_IF_MISSING:
        dst = _local(root, rel)
        if not os.path.exists(dst):
            shutil.copy2(_local(SEED_DIR, rel), dst)
            done.append("created " + rel)

    # VERSION last, so an interrupted upgrade is retried on the next start.
    if old_version != new_version:
        shutil.copy2(os.path.join(SEED_DIR, "VERSION"), os.path.join(root, "VERSION"))
        done.append("version %s -> %s" % (old_version, new_version))
    return done


def install_shims():
    """Stand-ins for the few Windows-only calls the app makes."""
    import subprocess

    if not hasattr(os, "startfile"):
        # "Open Output Folder" uses os.startfile, which only exists on Windows.
        def startfile(path, operation=None, *args, **kwargs):
            opener = "open" if sys.platform == "darwin" else "xdg-open"
            subprocess.Popen([opener, os.fspath(path)])

        os.startfile = startfile

    try:
        import tkinter
    except ImportError:
        return

    # The app calls iconbitmap() with a Windows .ico before setting the PNG
    # icon; Tk on macOS cannot load .ico and would raise before the PNG step.
    original = tkinter.Wm.wm_iconbitmap

    def wm_iconbitmap(self, bitmap=None, default=None):
        target = default if default is not None else bitmap
        if target and str(target).lower().endswith(".ico"):
            return ""
        return original(self, bitmap, default)

    tkinter.Wm.wm_iconbitmap = wm_iconbitmap
    tkinter.Wm.iconbitmap = wm_iconbitmap


def run_app(root):
    import marshal
    import types

    if sys.version_info[:2] != (3, 13):
        raise RuntimeError("ETL Pipeline needs Python 3.13, this is %s" % sys.version.split()[0])

    # Same import layout as the original bundle: top-level modules and src.*
    for p in (os.path.join(CODE_DIR, "src"), CODE_DIR):
        if p not in sys.path:
            sys.path.insert(0, p)

    with open(os.path.join(CODE_DIR, "gui_app.pyc"), "rb") as f:
        blob = f.read()
    if blob[:4] != PYC_MAGIC:
        raise RuntimeError("gui_app.pyc is not CPython 3.13 bytecode")
    code = marshal.loads(blob[16:])

    # gui_app takes its project root from its own __file__ when not frozen,
    # then exports it as AWB_PROJECT_ROOT and chdirs there; every other
    # module resolves config/, output/ and the templates from that variable.
    module = types.ModuleType("gui_app")
    module.__file__ = os.path.join(root, "gui_app.py")
    sys.modules["gui_app"] = module
    exec(code, module.__dict__)

    computed = getattr(module, "PROJECT_ROOT", None)
    if computed != root:
        # Defensive: re-point anything derived from an unexpected root.
        for name in ("PREFS_FILE", "ICON_ICO", "ICON_PNG"):
            value = getattr(module, name, None)
            if isinstance(value, str) and computed and value.startswith(computed):
                setattr(module, name, root + value[len(computed):])
        module.PROJECT_ROOT = root
        if hasattr(module, "_read_version"):
            module.APP_VERSION = module._read_version()
    os.environ["AWB_PROJECT_ROOT"] = root
    os.chdir(root)

    if sys.platform == "darwin":
        # Segoe UI / Cascadia Mono are Windows fonts; the log console needs a
        # monospaced font for its RUN SUMMARY table.
        module.UI_FAMILY = "Helvetica Neue"
        module.MONO_FAMILY = "Menlo"

    return module.main()


def _report_fatal(root, text):
    import subprocess

    log_path = None
    for folder in (os.path.join(root, "logs"), os.path.expanduser("~/Library/Logs")):
        try:
            os.makedirs(folder, exist_ok=True)
            log_path = os.path.join(folder, "launcher-error.log")
            with open(log_path, "a", encoding="utf-8") as f:
                f.write(text + "\n")
            break
        except OSError:
            log_path = None
    sys.stderr.write(text + "\n")
    if sys.platform == "darwin":
        message = text.strip().splitlines()[-1][:400]
        if log_path:
            message += "\n\n详细信息：" + log_path
        subprocess.run(
            ["osascript", "-e", "on run argv",
             "-e", 'display alert "ETL Pipeline 无法启动" message (item 1 of argv) as critical',
             "-e", "end run", message],
            check=False,
        )


def main():
    import traceback

    root = data_root()
    try:
        os.makedirs(root, exist_ok=True)
        seed_data_root(root)
        install_shims()
        return run_app(root)
    except SystemExit:
        raise
    except BaseException:
        _report_fatal(root, traceback.format_exc())
        return 1


if __name__ == "__main__":
    sys.exit(main())
