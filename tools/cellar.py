"""Start an issue worktree or run Wine Cellar on its private simulator."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import uuid


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def start(issue, common):
    if issue < 1:
        sys.exit("Expected a positive issue number.")
    info = json.loads(output("gh", "issue", "view", str(issue), "--json", "state,url"))
    if info["state"] != "OPEN" or "/issues/" not in info["url"]:
        sys.exit("Choose an open issue, not a pull request or closed task.")

    branch = f"task/{issue}"
    checkout = common.parent
    destination = checkout.with_name(checkout.name + "-worktrees") / f"task-{issue}"
    # Serialize only the shared fetch and claim, not the sessions' builds.
    with (common / "cellar-start.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        run("git", "fetch", "--no-tags", "origin")
        if destination.exists() or output("git", "branch", "--list", "-a", branch, f"remotes/origin/{branch}"):
            sys.exit(f"{branch} already exists. Check git worktree list and coordinate with its owner.")
        run("git", "worktree", "add", "--no-track", "-b", branch, destination, "origin/main", stdout=sys.stderr)
    print(destination)


def simulator(state, dispose):
    # Keep ownership outside the checkout: a branch cannot supply a device ID.
    if state.exists():
        udid = str(uuid.UUID(state.read_text().strip())).upper()
        devices = json.loads(output("xcrun", "simctl", "list", "devices", "-j"))["devices"]
        for group in devices.values():
            for device in group:
                if device["udid"] == udid:
                    if device["name"] != f"WineCellar-{state.parent.name}":
                        sys.exit("Unexpected simulator name. Refusing to use or delete it.")
                    if dispose:
                        run("xcrun", "simctl", "delete", udid)
                        state.unlink()
                    return udid
        state.unlink()  # Already removed in Xcode.
    if not dispose:
        udid = output("xcrun", "simctl", "create", f"WineCellar-{state.parent.name}", "iPhone 17")
        state.write_text(udid + "\n")
        return udid


def session(args, root):
    if not re.fullmatch(r"task/[1-9][0-9]*", output("git", "branch", "--show-current")):
        sys.exit("Run this from a task worktree created with start.")
    private = Path(output("git", "rev-parse", "--absolute-git-dir"))
    with (private / "cellar-session.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        udid = simulator(private / "cellar-simulator", args.command == "dispose")
        if args.command == "dispose":
            return
        derived = root / "DerivedData"
        print(f"Simulator: {udid}\nBuild directory: {derived}", flush=True)
        run("xcrun", "simctl", "bootstatus", udid, "-b")
        dev = args.command in ("dev", "preview")
        scheme = "WineCellarDev" if dev else "WineCellar"
        build = ["xcodebuild", "-project", "WineCellar.xcodeproj", "-scheme", scheme,
                 "-configuration", "Debug", "-destination", f"id={udid}", "-derivedDataPath", derived]
        if args.command == "test":
            run(*build, "-parallel-testing-enabled", "NO", *(f"-only-testing:{test}" for test in args.tests), "test")
        else:
            run(*build, "build")
            app = derived / f"Build/Products/Debug-iphonesimulator/{scheme}.app"
            bundle = "com.toitoitoi99.winecellar.dev" if dev else "com.toitoitoi99.winecellar"
            run("xcrun", "simctl", "install", udid, app)
            env = os.environ.copy()
            if dev:
                env["SIMCTL_CHILD_CELLAR_PREVIEW"] = "1" if args.command == "preview" else "0"
            else:
                env["SIMCTL_CHILD_CELLAR_TEST_STORE"] = udid
            run("xcrun", "simctl", "launch", "--terminate-running-process", udid, bundle, env=env)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("start", help="create a task worktree from origin/main").add_argument("issue", type=int)
    commands.add_parser("test", help="run specific XCTest selectors").add_argument("tests", nargs="+")
    commands.add_parser("run", help="launch a local-only Debug preview")
    commands.add_parser("dev", help="launch Wine Cellar Dev with its own persistent local cellar")
    commands.add_parser("preview", help="launch Wine Cellar Dev with fresh in-memory samples")
    commands.add_parser("dispose", help="delete this task's disposable simulator and test data")
    args = parser.parse_args()
    root = Path(output("git", "rev-parse", "--show-toplevel"))
    os.chdir(root)
    if not (root / "WineCellar.xcodeproj").is_dir():
        sys.exit("Run inside the Wine Cellar repository.")
    if args.command == "start":
        start(args.issue, Path(output("git", "rev-parse", "--path-format=absolute", "--git-common-dir")))
    else:
        session(args, root)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
