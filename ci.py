#!/usr/bin/env python3
"""The checks of this repository.

python3 ci.py            after a change: the Mac app and its checks, without a window
python3 ci.py --pr       once before review: also the iPhone and iPad app, and a real backend if the client changed
python3 ci.py --release  everything, with optimized builds. Opens windows and takes the focus

--layouts    only the iPhone app in a simulator: a few screens at normal and at the largest text. Part of --release
--no-layouts leave that out
--clean      forget earlier builds and results
--no-server  leave out the real backend

It runs at low priority. All checkouts on a Mac share the builds in ~/Library/Caches/waddleby-ci, so one run waits for
the other, and what passed with the same files and tools isn't checked again. The folder can be deleted at any time.

The real backend needs Docker and a checkout in ../backend or WADDLEBY_BACKEND_DIR. It uses a copy of what is committed
there and temporary containers. Only a release fails without it.
"""
import argparse
import fcntl
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import resource
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parent
CACHE = Path.home() / "Library/Caches/waddleby-ci"
SOURCE, LOGS, PASSED = CACHE / "source", CACHE / "logs", CACHE / "passed"
BACKEND = Path(os.environ.get("WADDLEBY_BACKEND_DIR") or ROOT.parent / "backend")
APP = ["Sources", "Packages", "Waddleby.xcodeproj", "Info.plist", "Signing.xcconfig",
       "Waddleby.entitlements", "Push-iOS.entitlements", "Push-macOS.entitlements"]
CLIENT = ["Sources/Server", "Tests/ChatComposeCheck.swift"]
# Xcode and Python make these. The framework is large and unpacked by hand, see CONTRIBUTING.md.
IGNORED = [".DS_Store", "xcuserdata", "__pycache__", ".swiftpm", "project.xcworkspace", "WebRTC.xcframework"]
FRAMEWORK = "Packages/CallAudio/WebRTC.xcframework"


class Failed(Exception):
    pass


class Skipped(Exception):
    pass


def output(*command):
    """What a command prints, or None if it fails."""
    try:
        done = subprocess.run([str(c) for c in command], capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return done.stdout.strip() if done.returncode == 0 else None


def git(*command, at=ROOT):
    return output("git", "-C", at, *command)


def wait_for_turn():
    """One run at a time on this Mac. The lock stays until this process and its commands end."""
    CACHE.mkdir(parents=True, exist_ok=True)
    lock = open(CACHE / "lock", "a+")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        lock.seek(0)
        print(f"Waiting for the run in {lock.read()}", flush=True)
        fcntl.flock(lock, fcntl.LOCK_EX)
    lock.truncate(0)
    lock.write(str(ROOT))
    lock.flush()
    return lock


def copy_inputs():
    """Writes only files whose content differs, so a build sees exactly what changed, whatever checkout was here before."""
    SOURCE.mkdir(exist_ok=True)
    subprocess.run(["rsync", "-rlp", "--checksum", "--delete", *(f"--exclude={name}" for name in IGNORED), *APP, "Tests", f"{SOURCE}/"],
                   cwd=ROOT, check=True)
    (SOURCE / FRAMEWORK).unlink(missing_ok=True)
    if (ROOT / FRAMEWORK).exists():
        (SOURCE / FRAMEWORK).symlink_to(ROOT / FRAMEWORK)


def content(names):
    """Changes with every change in these files and folders."""
    total = sha256()
    for path in sorted(p for name in names for p in (SOURCE / name, *(SOURCE / name).rglob("*"))):
        if path.is_file() and not set(IGNORED) & set(path.parts):
            total.update(f"{path} {sha256(path.read_bytes()).hexdigest()}\n".encode())
    return total.hexdigest()


def framework():
    """The unpacked framework by names, sizes and dates, because it is large. Empty if Xcode downloads it."""
    files = sorted(p for p in (ROOT / FRAMEWORK).rglob("*") if p.is_file())
    return [(str(p.relative_to(ROOT)), p.stat().st_size, p.stat().st_mtime_ns) for p in files]


def client_changed():
    """Compared with main, also what isn't committed. If Git can't tell, it counts as changed."""
    base = git("merge-base", "origin/main", "HEAD")
    return not base or git("diff", "--name-only", base, "--", *CLIENT) != "" or git("status", "--porcelain", "--", *CLIENT) != ""


class Run:
    def __init__(self, lock, tools, release, needs_backend):
        self.lock, self.tools, self.release, self.needs_backend = lock, tools, release, needs_backend
        self.configuration = "Release" if release else "Debug"
        self.failed, self.skipped = [], []

    def step(self, name, work, inputs, *also):
        """Runs one step and prints its time, unless it passed before with the same files and tools."""
        key = sha256(repr([name, self.configuration, self.tools, Path(__file__).read_text(), content(inputs), also]).encode()).hexdigest()
        passed, log, start = PASSED / key, LOGS / (re.sub(r"\W+", "-", name.lower()) + ".log"), time.time()
        if passed.exists():
            return print(f"same {name:<30} passed before as {passed.read_text()}", flush=True)
        result, reasons = "ok", []
        try:
            with open(log, "w") as out:
                work(out)
            passed.write_text(git("rev-parse", "--short", "HEAD") or "a copy without Git")
        except Skipped as reason:
            self.skipped.append(name)
            result, reasons = "skip", [reason]
        except Exception as problem:
            self.failed.append(name)
            lines = [l for l in log.read_text(errors="replace").replace(str(SOURCE), str(ROOT)).splitlines() if l.strip()]
            found = dict.fromkeys(l for l in lines if re.search(r"^(?!\s*\d*\s*\|).*(\berror: |Fatal error|Precondition failed|AssertionError)", l))
            result, reasons = "FAIL", [*(list(found)[:40] or lines[-8:]), problem, f"Log: {log}"]
        print("\n     ".join([f"{result:<5}{name:<30}{time.time() - start:6.1f} s", *map(str, reasons)]), flush=True)

    def call(self, out, *command, **options):
        out.flush()
        if subprocess.run([str(c) for c in command], stdout=out, stderr=subprocess.STDOUT, pass_fds=[self.lock.fileno()], timeout=1800, **options).returncode:
            raise Failed(f"{command[0]} failed")

    def build(self, out, sdk, *settings):
        """The app for one platform, with the Info.plist and signing of a local release build."""
        destination = {"macosx": "platform=macOS,arch=arm64", "iphoneos": "generic/platform=iOS"}.get(sdk, "generic/platform=iOS Simulator")
        products = CACHE / self.configuration / sdk
        # One run shows as many problems as possible, so it goes on after an error.
        self.call(out, "xcodebuild", "-quiet", "-jobs", "4", "-IDEBuildingContinueBuildingAfterErrors=YES", "-project", SOURCE / "Waddleby.xcodeproj", "-scheme", "Waddleby",
                  "-configuration", self.configuration, "-sdk", sdk, "-destination", destination, "-derivedDataPath", products / "data",
                  f"CONFIGURATION_BUILD_DIR={products}", "ARCHS=arm64", "COMPILER_INDEX_STORE_ENABLE=NO", "ENABLE_DEBUG_DYLIB=NO",
                  "CODE_SIGN_IDENTITY=-", "CODE_SIGN_STYLE=Manual", "CODE_SIGN_ENTITLEMENTS=", "DEVELOPMENT_TEAM=", *settings, "build")
        app = products / "Waddleby.app"
        if sdk != "iphoneos":
            self.call(out, "codesign", "--verify", "--strict", app)
        info = app / ("Contents/Info.plist" if sdk == "macosx" else "Info.plist")
        for key, value in (("CFBundleIdentifier", "app.waddleby"), ("CFBundleDisplayName", "Waddleby")):
            if output("plutil", "-extract", key, "raw", info) != value:
                raise Failed(f"{key} is not {value}")
        return products

    def mac(self, out):
        """The Mac app. The checks are linked to its objects, so the app is compiled once and needs no change to be checked."""
        products = self.build(out, "macosx", "ENABLE_TESTABILITY=YES", "OTHER_SWIFT_FLAGS=$(inherited) -enable-private-imports")
        objects = products / f"data/Build/Intermediates.noindex/Waddleby.build/{self.configuration}/Waddleby.build/Objects-normal/arm64"
        with tempfile.TemporaryDirectory(prefix="waddleby-check-") as work:
            app, name = Path(work) / "Waddleby.app", "app.waddleby.check." + re.sub(r"\W", "", Path(work).name[-8:])
            self.call(out, "cp", "-Rc", products / "Waddleby.app", app)
            self.call(out, "xcrun", "swiftc", "-swift-version", "6", "-default-isolation", "MainActor", "-parse-as-library", "-module-name", "AppCheck",
                      "-target", "arm64-apple-macosx27.0", "-I", objects, "-F", products,
                      *(SOURCE / f"Tests/{file}.swift" for file in ("AppCheck", "ServerChatCheck", "DeviceCheck")),
                      # Xcode's own list, because the object of a deleted file can still be there.
                      "-Xlinker", "-filelist", "-Xlinker", objects / "Waddleby.LinkFileList", "-Xlinker", "-e", "-Xlinker", "_waddleby_check", "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                      "-o", app / "Contents/MacOS/Waddleby")
            self.call(out, "plutil", "-replace", "CFBundleIdentifier", "-string", name, app / "Contents/Info.plist")
            self.call(out, "codesign", "--force", "--sign", "-", app)
            failed = []
            for group in ("server", "device", "app", *(["windows"] if self.release else [])):
                try:
                    self.call(out, sys.executable, "-B", SOURCE / "Tests/ChatStub.py", app / "Contents/MacOS/Waddleby", group,
                              preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CORE, (0, 0)))
                except Failed:
                    failed.append(group)
            subprocess.run(["defaults", "delete", name], capture_output=True)
            (Path.home() / f"Library/Preferences/{name}.plist").unlink(missing_ok=True)
            if failed:
                raise Failed("Failed checks: " + ", ".join(failed))

    def layouts(self, out):
        """A few screens of the iPhone app in a simulator of their own, linked like the checks of the Mac app."""
        products = self.build(out, "iphonesimulator", "ENABLE_TESTABILITY=YES")
        objects = products / f"data/Build/Intermediates.noindex/Waddleby.build/{self.configuration}-iphonesimulator/Waddleby.build/Objects-normal/arm64"
        simctl, pictures = ("xcrun", "simctl"), LOGS / "layouts"
        shutil.rmtree(pictures, ignore_errors=True)
        pictures.mkdir()
        with tempfile.TemporaryDirectory(prefix="waddleby-check-") as work:
            app = Path(work) / "Waddleby.app"
            self.call(out, "cp", "-Rc", products / "Waddleby.app", app)
            self.call(out, "xcrun", "--sdk", "iphonesimulator", "swiftc", "-swift-version", "6", "-default-isolation", "MainActor", "-parse-as-library", "-module-name", "LayoutCheck",
                      "-target", "arm64-apple-ios27.1-simulator", "-I", objects, "-F", products, SOURCE / "Tests/LayoutCheck.swift",
                      "-Xlinker", "-filelist", "-Xlinker", objects / "Waddleby.LinkFileList", "-Xlinker", "-e", "-Xlinker", "_waddleby_layouts", "-Xlinker", "-rpath", "-Xlinker", "@executable_path/Frameworks",
                      "-o", app / "Waddleby")
            self.call(out, "codesign", "--force", "--sign", "-", app)
            # Only one run at a time gets here, so a simulator with this name is left from one that was killed.
            for devices in json.loads(output(*simctl, "list", "devices", "-j") or '{"devices":{}}')["devices"].values():
                for old in devices:
                    if old["name"] == "Waddleby layouts":
                        self.call(out, *simctl, "delete", old["udid"])
            for model, sizes, wide in (("iPhone 17e", ("large", "accessibility-extra-extra-extra-large"), {}), ("iPhone Duo", ("large",), {"SIMCTL_CHILD_WIDE": "1"})):
                phone = output(*simctl, "create", "Waddleby layouts", model)
                if not phone:
                    raise Failed(f"no simulator for an {model}")
                try:
                    self.call(out, *simctl, "bootstatus", phone, "-b")
                    self.call(out, *simctl, "install", phone, app)
                    for size in sizes:
                        self.call(out, *simctl, "ui", phone, "content_size", size)
                        self.call(out, *simctl, "launch", "--console", phone, "app.waddleby", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                  env={**os.environ, **wide, "SIMCTL_CHILD_PICTURES": str(pictures)})
                finally:
                    subprocess.run([*simctl, "delete", phone], capture_output=True)
            # simctl also ends well if the app crashes.
            passed = {l for l in Path(out.name).read_text(errors="replace").splitlines() if l.startswith("PASS ")}
            if len(passed) != 15 or sum("largest" in l for l in passed) != 7:
                raise Failed(f"A screen isn't right. Pictures: {pictures}")
            unsaved = [l for l in sorted(passed) if not (pictures / re.sub(r"PASS (.+) at the (\w+) text size", r"\1-\2.png", l)).is_file()]
            if unsaved:
                raise Failed("The screens are right, but these pictures weren't saved: " + ", ".join(l.removeprefix("PASS ") for l in unsaved))

    def pairing(self, out):
        """Tests/ChatStub.py pairs by a copy of the contract. It has to be the one of that server release."""
        ours = json.loads((SOURCE / "Tests/PairDevice.json").read_text())
        released = git("show", f"{ours['release']}:contracts/client/v1/requests.schema.json", at=BACKEND)
        if not released:
            raise (Failed if self.needs_backend else Skipped)(f"no backend checkout with {ours['release']} at {BACKEND}")
        if json.loads(released)["$defs"]["PairDevice"] != ours["request"]:
            raise Failed(f"Tests/PairDevice.json is not what {ours['release']} accepts")

    def backend(self, out, commit):
        """The app's own client against a real backend, with a database and a bus that are gone afterwards."""
        script = "deploy/chat-test.sh"
        # Without that mode the script would run every backend test instead.
        found = git("show", f"{commit}:{script}", at=BACKEND)
        missing = (f"no backend checkout at {BACKEND}" if not found else "this backend is too old for it" if "\napple(){" not in found else
                   "Docker does not run" if not output("docker", "info") else "")
        if missing:
            raise Failed(f"Needed for a release: {missing}") if self.needs_backend else Skipped(missing)
        with tempfile.TemporaryDirectory(prefix="waddleby-backend-") as copy:
            archive = Path(copy) / "backend.tar"
            self.call(out, "git", "-C", BACKEND, "archive", "-o", archive, commit)
            self.call(out, "tar", "-xf", archive, "-C", copy)
            archive.unlink()
            app = SOURCE if '"$app/Server"' in found else flat_app(Path(copy) / "flat-app")
            try:
                self.call(out, "sh", script, "apple", cwd=copy, env={**os.environ, "WADDLEBY_APP_DIR": str(app)})
            except Failed:
                # Trouble with Docker or the backend says nothing about this app.
                if self.needs_backend or re.search(r"Starting the Apple client|\.swift:\d+:\d+: error: ", Path(out.name).read_text(errors="replace")):
                    raise
                raise Skipped(f"the backend did not start, see {out.name}")


def flat_app(folder):
    """This app for a backend up to v0.1.0-beta.15, which compiles six files by name. The first one gets the whole client."""
    (folder / "Sources").mkdir(parents=True)
    for name in ("ServerChat", "ChatModels", "WidgetClock", "ImageMarker", "RecentMessages"):
        (folder / f"Sources/{name}.swift").touch()
    client = sorted((SOURCE / "Sources/Server").glob("*.swift"))
    (folder / "Sources/ChatAPI.swift").write_text("\n".join(file.read_text() for file in client))
    (folder / "Tests").mkdir()
    shutil.copy(SOURCE / "Tests/ChatComposeCheck.swift", folder / "Tests")
    return folder


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for option in ("--pr", "--release", "--layouts", "--no-layouts", "--clean", "--no-server"):
        parser.add_argument(option, action="store_true")
    options, start = parser.parse_args(), time.time()
    os.nice(19)  # Also for everything this starts.
    lock = wait_for_turn()
    xcode, built_with = output("xcodebuild", "-version"), CACHE / "built-with"
    if not xcode:
        sys.exit("Xcode doesn't answer. Nothing was built or deleted.")
    # Another Xcode starts from nothing.
    if options.clean or not built_with.exists() or built_with.read_text() != xcode:
        for old in (SOURCE, LOGS, PASSED, CACHE / "Debug", CACHE / "Release"):
            shutil.rmtree(old, ignore_errors=True)
    for folder in (LOGS, PASSED):
        folder.mkdir(exist_ok=True)
    built_with.write_text(xcode)
    copy_inputs()
    run = Run(lock, [xcode, output("sw_vers", "-buildVersion"), framework()], options.release, options.release and not options.no_server)
    if options.release:
        print("This opens windows and takes the focus." + ("" if options.no_layouts else " It also creates two iPhone simulators, one after the other, starts them and deletes them again."), flush=True)
    if not options.layouts:
        run.step("Mac app and its checks", run.mac, [*APP, "Tests"])
        run.step("Pairing contract", run.pairing, ["Tests/PairDevice.json"])
    if (options.pr or options.release) and not options.layouts:
        # For devices, because that ships and has code that the simulator leaves out.
        run.step("iPhone and iPad app", lambda out: run.build(out, "iphoneos", "CODE_SIGNING_ALLOWED=NO"), APP)
        if options.no_server or not options.release and not client_changed():
            run.skipped.append("Real backend")
            print("skip Real backend: " + ("not wanted" if options.no_server else "the client is as on main"), flush=True)
        else:
            commit = git("rev-parse", "HEAD", at=BACKEND)
            run.step("Real backend", lambda out: run.backend(out, commit), CLIENT, commit)
    if options.layouts or options.release and not options.no_layouts:
        run.step("iPhone layouts", run.layouts, [*APP, "Tests/LayoutCheck.swift"])
    result = "FAILED: " + ", ".join(run.failed) if run.failed else "PASSED"
    print(result + (", skipped: " + ", ".join(run.skipped) if run.skipped else "") + f" in {time.time() - start:.0f} s")
    sys.exit(bool(run.failed))


if __name__ == "__main__":
    main()
