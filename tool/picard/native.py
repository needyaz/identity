"""Results lines from Swift and Gradle reports, for results.py: (status, file, name)."""
import os
import re
from collections import namedtuple
from xml.etree import ElementTree

PASSED, FAILED, NOT_RUN = "passed", "failed", "did not run"
STATUS = {"started": FAILED, "passed": PASSED, "failed": FAILED, "skipped": NOT_RUN}
WHAT = r"(?P<what>started|passed|failed|skipped)\b"

# XCTest, from xcodebuild or `swift test` on a Mac:
#   Test Case '-[LibTests.OldTests testFail]' failed (0.048 seconds).
OBJC = re.compile(r"Test [Cc]ase '-\[(?P<cls>[\w.]+) (?P<method>[^\]]+)\]' " + WHAT)
# xcodebuild's parallel runs (XCTest and Swift Testing), and `swift test` on Linux:
#   Test case 'OldTests.testPass()' passed on 'Clone 1 of iPhone 17 - App (91348)' (0.001 seconds)
#   Test case 'NewTests/passes()' passed on 'Clone 1 of iPhone 17 - App (91348)' (0.000 seconds)
#   Test Case 'OldTests.testPass' passed (0.0 seconds)
QUOTED = re.compile(r"Test [Cc]ase '(?P<id>[^'\[\]]+)' " + WHAT)
# Swift Testing's own lines. The leading mark differs by system, so any non-word will do:
#   ✔ Test passes() passed after 0.001 seconds.
#   ✘ Test fails() failed after 0.001 seconds with 1 issue.
#   ➜ Test skipped() skipped: "why"
#   ✔ Test "Adds two" passed after 0.001 seconds.
#   ✔ Test many(x:) with 2 test cases passed after 0.001 seconds.
#   ◇ Test deep() started.
TESTING = re.compile(r'^\W*Test (?P<id>"(?:\\.|[^"\\])*"|(?:`[^`]*`|[^\s"(`]+)\([^)]*\))'
                     r"(?: with \d+ test cases?)? " + WHAT)

Decl = namedtuple("Decl", "file suite func is_test display")
NOISE = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"', re.DOTALL)
TOKEN = re.compile(r"\b(?:class|struct|actor|enum|extension)\s+(?P<type>[\w.]+)"
                   r"|(?P<open>\{)|(?P<close>\})|\bfunc\s+`?(?P<func>[^\s(<`]+)")
DISPLAY = re.compile(r'@Test\(\s*"((?:\\.|[^"\\])*)"')


def files_under(folders, endings):
    for folder in folders:
        for here, inside, names in os.walk(folder):
            inside.sort()
            for name in sorted(names):
                if name.endswith(endings):
                    yield os.path.join(here, name)


def read(path):
    with open(path, encoding="utf-8", errors="replace") as file:
        return file.read()


def declarations(sources):
    """Every func of the Swift files, with the types it is in."""
    found = []
    for path in files_under(sources, (".swift",)):
        text = NOISE.sub(lambda m: m.group().replace("{", " ").replace("}", " "), read(path))
        stack, pending, since = [], None, 0
        for token in TOKEN.finditer(text):
            if token["type"] not in (None, "func", "var"):
                pending = token["type"].split(".")[-1]
            elif token["open"]:
                stack.append(pending)
                pending, since = None, token.end()
            elif token["close"]:
                stack and stack.pop()
                since = token.end()
            elif token["func"]:
                before = text[since:token.start()]
                shown = DISPLAY.search(before)
                found.append(Decl(os.path.relpath(path), tuple(s for s in stack if s), token["func"],
                                  "@Test" in before, shown[1] if shown else None))
                since = token.end()
    return found


def _in_class(decls, cls, method):
    """(status-line file, name) of a test whose class the log names."""
    last = re.split(r"[./]", cls)[-1]
    mine = [d for d in decls if d.suite and d.suite[-1] == last]
    exact = [d for d in mine if d.func == method]
    return (exact or mine)[0].file if mine else last, "%s/%s" % (cls, method)


def _named(match):
    """(class or "", method) of an id in quotes: Class.test(), Suite/test() or test()."""
    parts = re.split(r"[./]", re.sub(r"\([^)]*\)$", "", match["id"]))
    if "/" not in match["id"]:
        parts = parts[-2:]      # a module in front of Class.method is left out
    return "/".join(parts[:-1]), parts[-1]


def _scan(log):
    """({(class, method): status}, {Swift Testing id: [statuses, one for each run]})."""
    known, loose, running = {}, {}, {}
    for row in read(log).splitlines():
        match = OBJC.search(row)
        if match:
            known[(match["cls"].split(".")[-1], match["method"])] = STATUS[match["what"]]
            continue
        match = QUOTED.search(row)
        if match:
            known[_named(match)] = STATUS[match["what"]]
            continue
        match = TESTING.search(row)
        if not match:
            continue
        if match["what"] == "started":
            running[match["id"]] = running.get(match["id"], 0) + 1
        else:
            running[match["id"]] = running.get(match["id"], 0) - 1
            loose.setdefault(match["id"], []).append(STATUS[match["what"]])
    for one, count in running.items():
        if count > 0:       # started and never ended: the run died in it
            loose.setdefault(one, []).extend([FAILED] * count)
    return known, loose


def _testing_lines(decls, one, statuses):
    """Swift Testing does not print the suite: the sources say which it is."""
    if one.startswith('"'):
        mine = [d for d in decls if d.is_test and d.display == one[1:-1]]
        bare = one[1:-1]
    else:
        bare = re.sub(r"\([^)]*\)$", "", one).strip("`")
        mine = [d for d in decls if d.is_test and d.func == bare]
    worst = next((s for s in (FAILED, NOT_RUN, PASSED) if s in statuses))
    # Same name in several suites: each is claimed only if all ran and agree.
    if mine and (len(mine) == 1 or (len(mine) == len(statuses) and len(set(statuses)) == 1)):
        return [(worst, d.file, "/".join(d.suite + (d.func,))) for d in mine]
    return [(worst, mine[0].file if mine else bare, bare)]


def xcode_lines(log, sources=()):
    known, loose = _scan(log)
    decls = declarations(sources)
    lines = []
    for (cls, method), status in known.items():
        if cls:
            lines.append((status,) + _in_class(decls, cls, method))
        else:
            lines.extend(_testing_lines(decls, method + "()", [status]))
    for one, statuses in loose.items():
        lines.extend(_testing_lines(decls, one, statuses))
    return list(dict.fromkeys(lines))


def _source_of(classname, sources):
    """The .kt or .java file of a class, else its name as a path."""
    package, _, outer = classname.split("$")[0].rpartition(".")
    all_files = list(files_under(sources, (".kt", ".java")))
    named = [p for p in all_files if os.path.splitext(os.path.basename(p))[0] == outer]
    folder = package.replace(".", "/")
    named.sort(key=lambda p: not os.path.dirname(p).endswith(folder))
    declares = re.compile(r"\b(?:class|object)\s+%s\b" % re.escape(outer))
    found = named or [p for p in all_files if declares.search(read(p))]
    return os.path.relpath(found[0]) if found else classname.split("$")[0].replace(".", "/")


def junit_lines(paths, sources=()):
    reports = []
    for path in paths:
        reports += list(files_under([path], (".xml",))) if os.path.isdir(path) else [path]
    if not reports:
        raise OSError("no XML report under %s" % " ".join(paths))
    lines = []
    for report in reports:
        for case in ElementTree.parse(report).getroot().iter("testcase"):
            classname, method = case.get("classname", ""), case.get("name", "")
            status = PASSED
            if case.find("skipped") is not None:
                status = NOT_RUN
            if case.find("failure") is not None or case.find("error") is not None:
                status = FAILED
            short = classname.split(".")[-1]
            method = method[:-2] if method.endswith("()") else method
            lines.append((status, _source_of(classname, sources), "%s.%s" % (short, method)))
    return lines
