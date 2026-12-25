"""The results file of a test target: one line for each test, appended to
$PICARD_LOG_DIR/picard-results.tsv as <status>\\t<file>\\t<name>, status one of
"passed", "failed", "did not run". file is the test file's path from the app's folder;
name is the test's whole name (Dart: groups and name joined by spaces; Swift:
Class/testMethod; Gradle: Class.method). A test PICARD_TESTS names that no line matches
is written as "did not run". Several steps may append to the one file.

Command line, for an app's own script, run from the app's folder:
  python3 -B results.py flutter REPORT [--strip PREFIX] [--entry ENTRY_FILE]
      REPORT: what `flutter test` or `dart test --file-reporter json:REPORT` wrote
  python3 -B results.py xcode LOG [--sources DIR ...]     an xcodebuild or `swift test` log
  python3 -B results.py junit DIR_OR_FILE ... [--sources DIR ...]     Gradle's XML reports
Ends with status 1 and a FAIL: line only when the report cannot be read.
"""
import argparse
import json
import os
import re
import sys
from xml.etree import ElementTree

import native
import step

FILE_NAME = "picard-results.tsv"
PASSED, FAILED, NOT_RUN = "passed", "failed", "did not run"


def listed():
    """[(file, name)] of PICARD_TESTS; [] when the whole check is wanted."""
    lines = [line.strip() for line in os.environ.get("PICARD_TESTS", "").splitlines()]
    found = [line.partition("::")[::2] for line in lines if line]
    for file, _ in found:
        if not file or file.startswith("-"):
            raise ValueError("PICARD_TESTS: not a test file: %r" % file)
    return found


def plain(name):
    """A name as Picard compares it."""
    name = " ".join(name.split())
    while name.endswith(("...", "\u2026", "()")):
        name = name[:-3 if name.endswith("...") else -2 if name.endswith("()") else -1].rstrip()
    return name.replace(".", "/")


def same_file(one, other):
    one, other = os.path.normpath(one), os.path.normpath(other)
    return one == other or one.endswith("/" + other) or other.endswith("/" + one)


def matches(wanted, line):
    """Does the line (status, file, name) answer for the listed (file, name)?"""
    return same_file(wanted[0], line[1]) and plain(wanted[1]) in plain(line[2])


def clean(text):
    return re.sub(r"[\t\r\n]+", " ", text)


def _read_back(path):
    if not os.path.exists(path):
        return []
    with open(path, encoding="utf-8", errors="replace") as file:
        rows = [tuple(row.rstrip("\n").split("\t")) for row in file]
    return [row for row in rows if len(row) == 3]


def write(lines, fill=True):
    """Append the lines. With fill, add "did not run" for each listed test that none of them
    matches, and return those listed tests."""
    lines = [(status, clean(file), clean(name)) for status, file, name in lines]
    wanted = listed() if fill else []
    missed = [one for one in wanted if not any(matches(one, line) for line in lines)]
    path = os.path.join(step.log_dir(), FILE_NAME)
    old = _read_back(path)
    # A "did not run" an earlier step filled in gives way to the step that did run the test.
    stale = {(NOT_RUN, clean(f), clean(n)) for f, n in wanted
             if any(matches((f, n), line) for line in lines)}
    kept = [row for row in old if row not in stale]
    fillers = [(NOT_RUN, clean(f), clean(n)) for f, n in missed
               if not any(matches((f, n), row) for row in kept)]
    mode, rows = ("a", lines) if kept == old else ("w", kept + lines)
    with open(path, mode, encoding="utf-8") as file:
        file.write("".join("%s\t%s\t%s\n" % row for row in rows + fillers))
    return missed


def relative(path, root=".", strip=""):
    if strip and path.startswith(strip):
        path = path[len(strip):].lstrip("/")
    if os.path.isabs(path):
        path = os.path.relpath(os.path.realpath(path), os.path.realpath(root))
    return os.path.normpath(path) if path else path


def _events(report):
    with open(report, encoding="utf-8", errors="replace") as file:
        for row in file:
            try:
                event = json.loads(row)
            except ValueError:      # a run that was killed leaves half a line
                continue
            if isinstance(event, dict):
                yield event


def _status(done):
    if done.get("skipped"):
        return NOT_RUN
    return PASSED if done.get("result") == "success" else FAILED


def flutter_lines(report, strip="", entry="", root="."):
    """The lines of a JSON report. Tests of the suite `entry` are named "<file> <rest>"
    and are taken apart again. A test that started and never ended failed."""
    suites, tests, done = {}, {}, {}
    for event in _events(report):
        kind = event.get("type")
        if kind == "suite":
            suites[event["suite"]["id"]] = relative(event["suite"].get("path") or "", root, strip)
        elif kind == "testStart":
            tests[event["test"]["id"]] = event["test"]
        elif kind == "testDone":
            done[event["testID"]] = event
    lines = []
    for number, test in tests.items():
        end = done.get(number)
        status = _status(end) if end else FAILED
        if end and end.get("hidden") and status != FAILED:
            continue
        file, name = suites.get(test.get("suiteID"), ""), test.get("name", "")
        if entry and file == relative(entry, root) and ".dart " in name:
            head, _, name = name.partition(".dart ")
            file = head + ".dart"
        lines.append((status, file, name))
    return lines


def parser():
    top = argparse.ArgumentParser(prog="results.py")
    subs = top.add_subparsers(dest="what", required=True)
    flutter = subs.add_parser("flutter")
    flutter.add_argument("report")
    flutter.add_argument("--strip", default="")
    flutter.add_argument("--entry", default="")
    xcode = subs.add_parser("xcode")
    xcode.add_argument("log")
    junit = subs.add_parser("junit")
    junit.add_argument("paths", nargs="+")
    for sub in (xcode, junit):
        sub.add_argument("--sources", nargs="+", default=[])
    return top


def main(argv):
    args = parser().parse_args(argv)
    try:
        if args.what == "flutter":
            lines = flutter_lines(args.report, args.strip, args.entry)
        elif args.what == "xcode":
            lines = native.xcode_lines(args.log, args.sources)
        else:
            lines = native.junit_lines(args.paths, args.sources)
        write(lines)
    except (OSError, ValueError, KeyError, ElementTree.ParseError) as error:
        return step.fail("results", str(error))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
