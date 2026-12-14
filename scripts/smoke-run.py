#!/usr/bin/env python3
"""Launches the app bundle for a scripted or exploratory smoke run, isolated from the user's own setup.

    scripts/smoke-run.py [--app build/app/MacContestLogger.app] [--data DIR] [--sandbox] [--keep] [-- APP ARGS...]

- A copy of the bundle, re-signed ad hoc under the throwaway bundle identifier cz.ok1xoe.maccontestlogger.smoke:
  whatever AppKit writes into the defaults domain (window frames, the open/save panels' last folder) or the saved
  application state lands there and is removed at the end. The user's own `cz.ok1xoe.maccontestlogger` domain is
  never touched.
- MCL_INERT_HARDWARE=1 and MCL_INERT_NETWORK=1: no rig, serial port, audio device, cluster or callbook service.
- --sandbox (the App Store build, `scripts/appstore.sh app`): the copy keeps the sandbox entitlements and runs in the
  container of its own throwaway identifier cz.ok1xoe.maccontestlogger.smoke-sandbox. There is no MCL_DATA_DIR (the
  sandbox could not read it): the data folder is the container's, removed at the end unless --keep.
- A temporary MCL_DATA_DIR, or --data DIR (kept; the user's own data directory, anything inside it or any directory
  holding it is refused).
- The app runs as this script's child; its pid is printed. Signal only that pid, or this script: SIGINT, SIGTERM and
  SIGHUP sent to the script are passed on to the app (its regular quit) while it is an unreaped child. When the
  script ends, a still running app is killed.
- Further MCL_* variables of the caller (MCL_SMOKE_LANGUAGE, MCL_QUIT_TRACE, ...) pass through.
- Refuses to run while the screen is locked (or its state is unreadable). Sends no input events.
"""
import argparse
import os
import shutil
import signal
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True  # no __pycache__ next to the scripts
from mcl_launch import (clean_domain, container_data_dir, prepare_bundle, screen_locked, signal_child,
                        unsafe_data_dir)

DOMAIN = "cz.ok1xoe.maccontestlogger.smoke"
SANDBOX_DOMAIN = "cz.ok1xoe.maccontestlogger.smoke-sandbox"
ENTITLEMENTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "packaging", "appstore",
                            "MacContestLogger.entitlements")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", default="build/app/MacContestLogger.app")
    parser.add_argument("--data", default=None, help="data directory to use (kept); default: a temporary one")
    parser.add_argument("--sandbox", action="store_true", help="run with the App Store sandbox entitlements")
    parser.add_argument("--keep", action="store_true", help="keep the temporary directory")
    parser.add_argument("app_args", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    app_args = args.app_args[1:] if args.app_args[:1] == ["--"] else args.app_args

    if screen_locked():
        print("smoke-run: the screen is locked (or its state is unreadable); not launching the app", file=sys.stderr)
        return 2
    if not os.path.isdir(args.app):
        print(f"smoke-run: no app bundle at {args.app} (scripts/bundle.sh --config debug)", file=sys.stderr)
        return 2
    if args.data is not None:
        reason = unsafe_data_dir(args.data)
        if reason:
            print(f"smoke-run: refusing --data {args.data}: {reason}", file=sys.stderr)
            return 2

    if args.sandbox and args.data is not None:
        print("smoke-run: --data cannot be used with --sandbox", file=sys.stderr)
        return 2

    domain = SANDBOX_DOMAIN if args.sandbox else DOMAIN
    work = tempfile.mkdtemp(prefix="mcl-smoke-")
    process = None
    try:
        clean_domain(domain)
        env = dict(os.environ, MCL_INERT_HARDWARE="1", MCL_INERT_NETWORK="1")
        if args.sandbox:
            executable = prepare_bundle(args.app, work, domain, ENTITLEMENTS)
            data = container_data_dir(domain)
            env.pop("MCL_DATA_DIR", None)
        else:
            executable = prepare_bundle(args.app, work, domain)
            data = args.data if args.data is not None else os.path.join(work, "data")
            os.makedirs(data, exist_ok=True)
            env["MCL_DATA_DIR"] = data
        process = subprocess.Popen([executable] + app_args, env=env)

        def forward(signo, _frame):
            signal_child(process, signo)

        for signo in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            signal.signal(signo, forward)
        print(f"smoke-run: pid {process.pid}, data {data}, defaults domain {domain}", flush=True)
        status = process.wait()
        print(f"smoke-run: the app ended with status {status}")
        return 0 if status == 0 else 1
    finally:
        for signo in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            signal.signal(signo, signal.SIG_DFL)
        if process is not None and signal_child(process, signal.SIGKILL):
            process.wait()
        clean_domain(domain)
        if args.sandbox and not args.keep:
            shutil.rmtree(container_data_dir(domain), ignore_errors=True)
        if args.keep:
            print(f"smoke-run: kept {work}")
        else:
            shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
