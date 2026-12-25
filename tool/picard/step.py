"""Run one step of a check: a deadline, a log in Picard's log folder, one FAIL: line.

Command line: python3 -B step.py NAME [--timeout SECONDS] -- COMMAND...
"""
import argparse
import os
import re
import signal
import subprocess
import sys
import time
from collections import namedtuple

FAIL_PREFIX = "FAIL:"
TELLING = re.compile(r"error|exception|fail|expected|denied|not found", re.IGNORECASE)
DEFAULT_TIMEOUT = 1800

Result = namedtuple("Result", "code why said_fail")
_running = set()


def log_dir():
    folder = os.path.abspath(os.environ.get("PICARD_LOG_DIR") or os.path.join("build", "logs"))
    os.makedirs(folder, exist_ok=True)
    return folder


def fail(name, why):
    """Print the one line of a failed check and return its exit status."""
    print("%s %s: %s" % (FAIL_PREFIX, name, why), flush=True)
    return 1


def end_group(process, grace=10):
    """End a child this run started, with everything in its process group."""
    for sign in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(process.pid, sign)
        except (ProcessLookupError, PermissionError):
            return
        try:
            process.wait(timeout=grace)
            return
        except subprocess.TimeoutExpired:
            continue


def _stopped(number, _frame):
    for process in list(_running):
        end_group(process, grace=5)
    raise SystemExit(fail("step", "stopped by signal %d" % number))


def end_children_when_stopped():
    """Call once, from the main thread: a stopped check leaves no process behind."""
    for number in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
        signal.signal(number, _stopped)


def why_of(lines, code):
    told = [line for line in lines if TELLING.search(line)]
    last = (told or lines or ["no output"])[-1]
    return "exit %d: %s" % (code, last.strip()[:200])


def run(name, command, timeout=DEFAULT_TIMEOUT, cwd=None, env=None, echo=True):
    """Run a command into <log folder>/<name>.log. Prints no FAIL: line itself."""
    path = os.path.join(log_dir(), name + ".log")
    full_env = dict(os.environ, **(env or {}))
    deadline = time.monotonic() + timeout
    with open(path, "wb") as log, open(path, "rb") as tail:
        try:
            process = subprocess.Popen(command, cwd=cwd, env=full_env, stdin=subprocess.DEVNULL,
                                       stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
        except OSError as error:
            return Result(127, "cannot start %s: %s" % (command[0], error.strerror), False)
        _running.add(process)
        hung = False
        try:
            while time.monotonic() < deadline and process.poll() is None:
                _copy(tail, echo)
                time.sleep(0.5)
            hung = process.poll() is None
        finally:
            if process.poll() is None:
                end_group(process)
            _running.discard(process)
        _copy(tail, echo)
    with open(path, "r", errors="replace") as log:
        lines = [line.rstrip() for line in log if line.strip()]
    said = any(line.startswith(FAIL_PREFIX) for line in lines) and echo
    if hung:
        return Result(124, "machine fault: still running after %d s" % timeout, False)
    if process.returncode == 0:
        return Result(0, "", False)
    return Result(process.returncode, why_of(lines, process.returncode), said)


def _copy(tail, echo):
    text = tail.read()
    if echo and text:
        sys.stdout.write(text.decode("utf-8", "replace"))
        sys.stdout.flush()


def check(name, command, **options):
    """Run a step and, if it failed and said nothing itself, print its FAIL: line."""
    result = run(name, command, **options)
    if result.code == 0:
        return 0
    return 1 if result.said_fail else fail(name, result.why)


def main(argv):
    parser = argparse.ArgumentParser(prog="step.py")
    parser.add_argument("name")
    parser.add_argument("--timeout", type=int, default=DEFAULT_TIMEOUT)
    if "--" not in argv:
        return fail("step", "no command after --")
    cut = argv.index("--")
    args = parser.parse_args(argv[:cut])
    command = argv[cut + 1:]
    if not command:
        return fail(args.name, "no command")
    end_children_when_stopped()
    return check(args.name, command, timeout=args.timeout)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
