"""Helper for run-tests.sh in this folder: parses kickstart files with pykickstart.

It began as a copy of OZO-Kickstart-Library's tests/kscheck.py, when the lab's
kickstart moved here (2026-12-09). The library keeps its own copy for its
example guests, without the lab checks.

Subcommands:
  version FILE          Print the ksvalidator version (for example RHEL10)
                        taken from the file's "# Version : RHELn" header,
                        checked against the release in the "url" line and in
                        every "repo" line.
  extract VER FILE DIR  Write each shell script section (%pre, %post and so
                        on) to DIR, one file per section, and print
                        "<shell> <path>" for each; <shell> is "bash", "sh" or
                        "skip" (another interpreter).
  lint VER FILE         Run the policy and regression checks; print one line
                        per failure and exit 1 if there are any.

The shell checks read the script sections with a small tokenizer (quotes,
comments, here-documents, $(...), compound commands), not a full shell
parser. They are heuristics against honest mistakes, and they fail closed:
a script the tokenizer can't follow is reported, not skipped.

Run it with "python3 -I" so nothing is imported from the current directory.
"""

import datetime
import functools
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import warnings

from pykickstart.constants import (KS_SCRIPT_ONERROR, KS_SCRIPT_POST,
                                   KS_SCRIPT_PRE, KS_SCRIPT_PREINSTALL,
                                   KS_SCRIPT_TRACEBACK)
from pykickstart.parser import KickstartParser
from pykickstart.version import makeVersion

# Map pykickstart script types to the names used in extracted file names
SCRIPT_NAMES = {
    KS_SCRIPT_PRE: "pre",
    KS_SCRIPT_POST: "post",
    KS_SCRIPT_TRACEBACK: "traceback",
    KS_SCRIPT_PREINSTALL: "pre-install",
    KS_SCRIPT_ONERROR: "onerror",
}

# Where OZO-Kickstart-Library's example guests are published; a lab kickstart must not name it
PUBLISH_URL = "https://repositories.onezeroone.dev/ks/"

# The OZO Linux Lab VMs: the human's literal requirements, by file name.
# A lab file (see is_lab) with no entry here fails, so a renamed copy can't drop them.
LAB_PREFIX = "ozo-linux-lab-"
LAB_PINS = {
    "ozo-linux-lab-almalinux-10-vm.cfg": {
        "ip": "172.16.1.3",
        "netmask": "255.255.255.0",
        "gateway": "172.16.1.1",
        "nameserver": "1.1.1.1",
        "hostname": "ozo-lab-alma10",
        "disk": "SCSI LUN 0",
    },
}

# Guest fixtures (see fixtures/) whose users may log in over SSH with a password; every
# other file must turn passwords off (see check_ssh). Adding a name here is a
# decision to accept the risk.
PASSWORD_SSH = ("guest.onezeroone.dev-ks.cfg", "ozo-almalinux-10-guest-ks.cfg")

# Hosts of distribution mirrors, whose repo URLs must carry the release
DISTRO_HOSTS = ("almalinux.org", "rockylinux.org", "centos.org", "redhat.com",
                "fedoraproject.org", "oracle.com")

# Commands that change passwords or password ageing (the same list as the preseed library's)
AGEING = ("passwd", "chage", "chpasswd", "chgpasswd", "usermod", "useradd", "newusers", "lpasswd",
          "lchage", "lusermod", "pwconv", "pwunconv", "vipw", "pwck")

# Tools the lab's guard may use besides sleep, logger, ssh-keygen (all stubs in the tests) and the
# shell's built-ins (as in the Debian suite, whose guard has no ssh-keygen)
GUARD_TOOLS = ("awk", "cat", "cut", "expr", "grep", "head", "sed", "tail", "tr", "wc")
GUARD_TIMEOUT = 10

# Good sleeps the guard must get through before the checks believe it waits for good
WAIT_ROUNDS = 20

# The file the guard writes and the kickstart includes: the lines that name the OS disk
DISK_FILE = "/tmp/ozo-disk.cfg"

# What the guard writes to standard error once it has named the disk it chose, followed by "/dev/<name>,"; the install's logs keep it
CHOSEN_LOG = "ozo-guard: The OS disk is"

# The machines' disks the guard must sort out: (description; each disk's SCSI address, name and size in
# sectors, where 0 means the minimum and -1 one sector less; the kind of refusal, or None if the guard
# should let it through; and the disk it must choose)
SMALL = 10 * 1024 * 1024 * 2
DISK_CASES = (
    ("a missing first disk", (), "disk", None),
    ("a 10 GiB first disk", (("0:0:0:0", "sda", SMALL),), "disk", None),
    ("a first disk one sector under the minimum", (("0:0:0:0", "sda", -1),), "disk", None),
    ("a first disk whose size can't be read", (("0:0:0:0", "sda", "?"),), "disk", None),
    ("a first disk of the minimum size", (("0:0:0:0", "sda", 0),), None, "sda"),
    ("data disks before the first disk", (("0:0:0:1", "sda", SMALL), ("0:0:0:2", "sdb", SMALL), ("0:0:0:0", "sdc", 0)), None, "sdc"),
    ("big data disks before the first disk", (("0:0:0:1", "sda", 0), ("0:0:0:10", "sdb", 0), ("0:0:0:0", "sdc", 0)), None, "sdc"),
    ("a first disk named sdaa on another host", (("0:0:0:1", "sda", SMALL), ("12:0:0:0", "sdaa", 0)), None, "sdaa"),
    ("a DVD drive at LUN 0 of another host", (("0:0:0:0", "sr0", 0), ("1:0:0:1", "sda", SMALL), ("1:0:0:0", "sdb", 0)), None, "sdb"),
    ("a small first disk and a big data disk named sda", (("0:0:0:1", "sda", 0), ("0:0:0:0", "sdb", SMALL)), "disk", None),
    ("no first disk but big data disks", (("0:0:0:1", "sda", 0), ("0:0:0:10", "sdb", 0)), "disk", None),
    ("big disks at LUN 0 of another target or channel", (("0:0:1:0", "sda", 0), ("0:1:0:0", "sdb", 0)), "disk", None),
    ("a big disk that isn't SCSI", (("none", "vda", 0),), "disk", None),
    ("only a DVD drive at LUN 0", (("0:0:0:0", "sr0", 0),), "disk", None),
    ("two first disks", (("0:0:0:0", "sda", 0), ("1:0:0:0", "sdb", 0)), "many", None),
    ("two first disks, one of them small", (("0:0:0:0", "sda", SMALL), ("1:0:0:0", "sdb", 0)), "many", None),
)

# The SMBIOS strings (system vendor and product name) of a Hyper-V virtual machine
HYPERV = ("Microsoft Corporation", "Virtual Machine")

# The file in the installer that holds the ISO's optional SSH public keys; and, for the tests, keys
# that the ssh-keygen stub takes for good ones and for damaged ones, JUNK with no newline (none is a real key)
KEY_FILE = "/ozo-root-keys.cfg"
KEY_LOG = "/mnt/sysroot/root/ozo-root-key.log"
GOOD_KEY = "ssh-ed25519 GOODKEY1 ozo-lab-operator\n"
OTHER_KEY = "ssh-ed25519 GOODKEY2 ozo-lab-operator\n"
BAD_KEY = "ssh-ed25519 DAMAGED ozo-lab-operator\n"
JUNK = "junk"

# The stub: like ssh-keygen -lf, it prints a line for each good key, skips the bad ones, and fails only if none is good
KEYGEN_STUB = """#!/bin/sh
found=0
while read -r type key _comment || test -n "$type"; do
    case $key in
        GOODKEY*) echo "256 SHA256:$key"; found=1;;
    esac
done < "$2"
test "$found" -eq 1 || exit 255
"""

# The only password commands allowed after root's expiry, and only in the key section once the ISO's
# key is written: lock root's password by replacing its hash with "!" (usermod -L would keep the
# published hash behind the "!", for an unlock to bring back), then lift the expiry by emptying
# the last change (a date would depend on the installer's clock). check_lab_key runs them on a
# fake shadow file, to prove the order and that every other case leaves the password expired.
KEY_LOCK = ["chroot", "/mnt/sysroot", "usermod", "-p", "!", "root"]
KEY_UNEXPIRE = ["chroot", "/mnt/sysroot", "chage", "-d", "-1", "root"]

# Root's line in the fake shadow file: a password, expired (last changed on day 0), never too old
SHADOW_ROOT = "root:$6$salt$hash:0:0:99999:7:::\n"

# The chroot stub, for the fake installed system at {root}: it runs only "usermod -p ! root",
# "chage -d -1 root", and the older "usermod -L root" (which keeps the hash behind a "!") and
# "chage -d <date> root", on {root}/etc/shadow, and fails as told by a file named after the command
CHROOT_STUB = """#!/bin/sh
test "$1" = '{root}' || exit 125
shadow='{root}/etc/shadow'
shift
test ! -e "{root}/../fail-$1" || exit 1
case "$#:$*" in
    "3:usermod -L root") program='$1 == "root" && $2 !~ /^!/ {{ $2 = "!" $2 }} 1' ;;
    "4:usermod -p ! root") program='$1 == "root" {{ $2 = "!" }} 1' ;;
    "4:chage -d -1 root") program='$1 == "root" {{ $3 = "" }} 1' ;;
    "4:chage -d "*" root") program='$1 == "root" {{ $3 = value }} 1' ;;
    *) echo "chroot stub: unexpected command: $*" >&2; exit 125 ;;
esac
awk -F: -v OFS=: -v value="$3" "$program" "$shadow" > "$shadow.new" && mv "$shadow.new" "$shadow"
"""

# The date stub: the installer's clock at its worst, never set, so "date +%F" gives 1970-01-01 (day 0)
DATE_STUB = """#!/bin/sh
test "$*" = '+%F' || exit 125
echo 1970-01-01
"""

# Root's password after the key section, as (locked, expired): with the ISO's key, locked and not
# expired; with none, or after a failure, as %post left it; and FOLDER, for an authorized_keys that
# is a folder and so can't be written
LOCKED = (True, False)
EXPIRED = (False, True)
FOLDER = object()
# A fault for the key section: appending the ISO's key file stores only its first line, and exits 0.
# Only a cat whose output isn't a pipe (so not "$(cat ...)") and that reads only that file does it
APPEND = "append"
APPEND_STUB = """#!/bin/sh
if test "$#" -eq 1 && test "$1" = '{keys}' && test ! -p /dev/stdout; then
    head -n 1 "$1"
    exit 0
fi
exec '{cat}' "$@"
"""


# A real SSH public key, as text
PUBLIC_KEY = re.compile(r"(ssh-[a-z0-9]+|ecdsa-sha2-[a-z0-9-]+|sk-[a-z0-9@.-]+)\s+AAAA")

# Commands whose effect the checks can't follow; they fail anywhere (as in the preseed library)
UNANALYSABLE = ("eval", ".", "source", "alias", "trap")

# Commands that could fail in the lab VM's %post; its SSH drop-in comes before any of them (see check_lab_order)
FALLIBLE = ("dnf", "rpm", "curl", "wget", "git", "sed", "systemctl", "dracut", "sha256sum")

# Commands that run code the checks can't read
RUNNERS = ("sh", "bash", "dash", "ksh", "zsh", "eval", "source", ".", "su", "runuser",
           "xargs", "python", "python3", "perl")

# Commands that end the script, so nothing after them runs
EXITS = ("exit", "return", "logout", "exec")

# Commands that run another command; stripped to find the real one
WRAPPERS = ("sudo", "env", "command", "builtin", "nohup", "nice", "ionice", "time",
            "setsid", "chroot", "timeout", "stdbuf")

# Shell operators, longest first; redirections and command separators among them
OPERATORS = ("<<<", "<<-", ";;&", "&>>", ";;", ";&", "&&", "||", "|&", ">>", "<<", ">&",
             "<&", ">|", "<>", "&>", ";", "&", "|", "(", ")", "<", ">")
REDIRECTS = ("<<<", "<<-", "&>>", ">>", "<<", ">&", "<&", ">|", "<>", "&>", "<", ">")
WRITES = (">", ">>", ">|", "&>", "&>>")
SEPARATORS = (";", "&", "&&", "||", "|", "|&", ";;", ";&", ";;&", "\n")
# Separators around a command that runs unconditionally in the foreground
PLAIN = ("start", ";", "\n", "end")
# Compound-command closers and the openers they match
CLOSERS = {"fi": ("if",), "done": ("while", "until", "for"), "esac": ("case",), "}": ("{",)}


class ShellError(Exception):
    """A script the tokenizer can't follow."""


class Command:
    """One simple command: its words, redirections and where it sits."""

    def __init__(self, before, depth):
        self.words = []
        # Redirections as (operator, target, here-document or None)
        self.redirs = []
        self.before = before
        self.after = "end"
        self.depth = depth
        self.negated = False
        # The blocks it's in, outermost first, as (opener, serial number, branch): "cond" for an if's
        # or loop's condition, then "then", "else", "elif", "elif-then" or "do"; "body" for the rest
        self.path = ()

    def text(self):
        """Return the command's words and redirections as one string, for messages."""
        return " ".join(self.words + ["%s %s" % (op, target) for op, target, _ in self.redirs])

    def mentions(self, pattern):
        """Return True if a word or a redirection target matches the pattern."""
        return any(re.search(pattern, w) for w in self.words + [t for _, t, _ in self.redirs])


def read_lines(path):
    """Return the file's lines without line endings (CRLF or LF)."""
    with open(path, encoding="utf-8") as handle:
        return handle.read().splitlines()


def parse(version, path, disk_lines=None):
    """Parse the kickstart and return its handler; with disk_lines, as if they were in place of "%include DISK_FILE".

    Parse errors aren't fatal here, so the checks still run on a file that
    ksvalidator rejects; run-tests.sh reports the ksvalidator failure itself,
    so pykickstart's own warnings are silenced here.
    """
    # Create a parser that collects errors instead of stopping at the first
    parser = KickstartParser(makeVersion(version), errorsAreFatal=False, missingIncludeIsFatal=False)
    # Silence warnings; read and parse the file
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        # Determine if the disk lines stand in for the file that %pre writes
        if disk_lines is None:
            parser.readKickstart(path)
        else:
            parser.readKickstartFromString("\n".join(
                disk_lines if line.split() == ["%include", DISK_FILE] else line for line in read_lines(path)) + "\n")
    return parser.handler


def source_urls(lines):
    """Return (where, url) for each URL in the file's url and repo lines.

    Read from the raw text, because the ksvalidator version isn't known yet.
    """
    # Control variable
    sources = []
    # Iterate over the lines; collect the URLs from url and repo lines
    for line in lines:
        match = re.match(r"^\s*(url|repo)\b(.*)$", line)
        # Determine if the line is not a url or repo line
        if not match:
            # Line is something else; skip it
            continue
        # Name the source: "url", or "repo <name>"
        where = match.group(1)
        name = re.search(r"--name[= ]\"?([^\"\s]+)\"?", match.group(2))
        # Determine if the line is a repo line with a name
        if where == "repo" and name:
            # Repo has a name; add it
            where = "repo " + name.group(1)
        # Iterate over the URL options on the line; keep each URL
        for option in re.finditer(r"--(?:url|baseurl|mirrorlist|metalink)[= ]\"?([^\"\s]+)\"?",
                                  match.group(2)):
            sources.append((where, option.group(1)))
    return sources


def is_distro(url):
    """Return True if the URL is on a distribution mirror."""
    host = re.match(r"^[a-z]+://([^/]+)", url)
    return bool(host and host.group(1).endswith(DISTRO_HOSTS))


def release_of(url):
    """Return the major release in a URL (for example "10"), or None.

    Understands a release after a distribution name (/almalinux/10/,
    /rhel/10/, /el10/, repo=epel-10) and, on distribution mirrors only, any
    release path segment (/mirrorlist/10/).
    """
    # Find a release that follows a distribution name
    match = re.search(r"(?:^|[/._=:-])(?:el|rhel|epel|centos|almalinux|alma|rocky|rockylinux)"
                      r"[/_-]?(\d{1,2})(?:\.\d+)?(?=$|[/._&:?-])", url)
    # Determine if a distribution name gave the release
    if match:
        # Release found; return it
        return match.group(1)
    # Determine if the URL is on a distribution mirror
    if is_distro(url):
        # Find the first path segment that is a release number, such as /10/ or /9.5/
        match = re.search(r"/(\d{1,2})(?:\.\d+)?(?=/|$)", url)
        return match.group(1) if match else None
    # Third-party URL without a recognisable release
    return None


def cmd_version(path):
    """Print the ksvalidator version for the file, or fail."""
    # Control variables
    header = None
    problems = []
    lines = read_lines(path)
    # Iterate over the lines; take the first "# Version : RHELn" header
    for line in lines:
        match = re.match(r"^#\s*Version\s*[:=]\s*(RHEL\d+)\s*$", line)
        # Determine if the line is the header
        if match:
            # Line is the header; keep its version and stop looking
            header = match.group(1)
            break
    # Determine if no header was found
    if header is None:
        # No header found; report it and fail
        print("no '# Version : RHELn' header line", file=sys.stderr)
        return 1
    sources = source_urls(lines)
    # Determine if there's no url source to take the release from (cdrom, harddrive and so on)
    if not [s for s in sources if s[0] == "url"]:
        # No url source; record it
        problems.append("can't derive the release: no url line with --url, --mirrorlist or "
                        "--metalink (cdrom and other install sources aren't supported)")
    # Iterate over the sources; cross-check each one's release against the header
    for where, url in sources:
        release = release_of(url)
        # Determine if the URL follows the installer's release
        if "$releasever" in url:
            # URL follows the installer; nothing to check
            continue
        # Determine if no release is in the URL
        if release is None:
            # Determine if the source is a third-party repo, which needn't name the release (for example pkgs.k8s.io)
            if where != "url" and not is_distro(url):
                # Third-party repo; skip it
                continue
            # No release; record it
            problems.append("can't derive the release from %s '%s'" % (where, url))
        # ElseIf determine if the release differs from the header
        elif release != header[4:]:
            # Releases differ; record it
            problems.append("header says %s but %s is release %s" % (header, where, release))
    # Determine if anything is wrong
    if problems:
        # Something is wrong; report it and fail
        print("; ".join(problems), file=sys.stderr)
        return 1
    # Header is valid; print it
    print(header)
    # Return
    return 0


def shell_of(interp):
    """Return the shellcheck dialect for an interpreter, or "skip"."""
    # Take the interpreter's name; no interpreter means /bin/sh
    name = os.path.basename(interp or "/bin/sh")
    # Determine if the interpreter is bash
    if name == "bash":
        # Interpreter is bash; return bash
        return "bash"
    # Determine if the interpreter is sh
    if name == "sh":
        # Interpreter is sh; return sh
        return "sh"
    # Interpreter is something else; return skip
    return "skip"


def cmd_extract(version, path, outdir):
    """Write each script section to outdir and print its shell and path."""
    handler = parse(version, path)
    base = os.path.basename(path)
    # Iterate over the script sections; write each to its own file with LF endings
    for number, script in enumerate(handler.scripts, start=1):
        shell = shell_of(script.interp)
        out = os.path.join(outdir, "%s-%d-%s.sh"
                           % (base, number, SCRIPT_NAMES.get(script.type, "script")))
        with open(out, "w", encoding="utf-8", newline="\n") as handle:
            handle.write("#!%s\n" % (script.interp or "/bin/sh"))
            handle.write(script.script.replace("\r\n", "\n"))
        print("%s %s" % (shell, out))
    return 0


def script_text(script):
    """Return a script section's text with LF line endings."""
    return script.script.replace("\r\n", "\n")


def describe(script):
    """Name a script section for messages, for example "%post (line 124)"."""
    return "%%%s (line %d)" % (SCRIPT_NAMES.get(script.type, "script"), script.lineno)


def match_close(text, start):
    """Return the index just after the bracket that closes text[start] ("(" or "{")."""
    # Control variables
    opener = text[start]
    closer = ")" if opener == "(" else "}"
    depth = 0
    index = start
    # Iterate over the characters; count brackets, skipping quoted text
    while index < len(text):
        char = text[index]
        # Determine if the character escapes the next one
        if char == "\\":
            # Character escapes the next one; skip both
            index += 2
            continue
        # Determine if a quoted string starts here
        if char in "'\"":
            end = text.find(char, index + 1)
            # Determine if the string never ends
            if end < 0:
                # String never ends; stop
                raise ShellError("unterminated quote inside $%s...%s" % (opener, closer))
            # Skip the string
            index = end + 1
            continue
        # Count the brackets
        if char == opener:
            depth += 1
        elif char == closer:
            depth -= 1
            # Determine if this bracket closes the first one
            if depth == 0:
                # Bracket closes the first one; return the index after it
                return index + 1
        index += 1
    raise ShellError("unterminated $%s...%s" % (opener, closer))


def read_word(text, index):
    """Read one shell word from text[index]; return (word, quoted, next index).

    Quotes and backslashes are removed; $(...), ${...} and `...` are kept as
    written, so a command inside them stays part of the word.
    """
    # Control variables
    parts = []
    quoted = False
    # Iterate over the characters until blank space or an operator ends the word
    while index < len(text):
        char = text[index]
        # Determine if the word ends here
        if char in " \t\n;&|()<>":
            break
        # Determine if a backslash escapes the next character (or joins two lines)
        if char == "\\":
            # Determine if it joins two lines
            if text[index + 1:index + 2] != "\n":
                # Backslash escapes the next character; keep that character
                parts.append(text[index + 1:index + 2])
                quoted = True
            index += 2
            continue
        # Determine if a single-quoted or $'...' string starts here
        if char == "'" or text.startswith("$'", index):
            start = index + (2 if char == "$" else 1)
            end = start
            # Find the closing quote; a $'...' string allows \'
            while end < len(text) and text[end] != "'":
                end += 2 if (char == "$" and text[end] == "\\") else 1
            # Determine if the string never ends
            if end >= len(text):
                # String never ends; stop
                raise ShellError("unterminated single quote")
            parts.append(text[start:end])
            quoted = True
            index = end + 1
            continue
        # Determine if a double-quoted string starts here
        if char == '"':
            index += 1
            # Iterate over the string's characters until the closing quote
            while index < len(text) and text[index] != '"':
                # Determine if a backslash escapes the next character
                if text[index] == "\\" and index + 1 < len(text):
                    parts.append(text[index + 1] if text[index + 1] in '"\\$`' else text[index:index + 2])
                    index += 2
                # ElseIf determine if a $(...) or ${...} starts here
                elif text[index] == "$" and text[index + 1:index + 2] in ("(", "{"):
                    end = match_close(text, index + 1)
                    parts.append(text[index:end])
                    index = end
                else:
                    parts.append(text[index])
                    index += 1
            # Determine if the string never ends
            if index >= len(text):
                # String never ends; stop
                raise ShellError("unterminated double quote")
            quoted = True
            index += 1
            continue
        # Determine if a $(...), $((...)) or ${...} starts here
        if char == "$" and text[index + 1:index + 2] in ("(", "{"):
            end = match_close(text, index + 1)
            parts.append(text[index:end])
            index = end
            continue
        # Determine if a backquoted command starts here
        if char == "`":
            end = index + 1
            # Find the closing backquote, skipping escaped characters
            while end < len(text) and text[end] != "`":
                end += 2 if text[end] == "\\" else 1
            # Determine if it never ends
            if end >= len(text):
                # Backquote never ends; stop
                raise ShellError("unterminated backquote")
            parts.append(text[index:end + 1])
            index = end + 1
            continue
        parts.append(char)
        index += 1
    return "".join(parts), quoted, index


def read_heredocs(text, index, pending):
    """Read the bodies of the pending here-documents from text[index]; return the next index."""
    lines = text[index:].split("\n")
    used = 0
    # Iterate over the here-documents in the order they were opened
    for heredoc in pending:
        body = []
        # Iterate over the lines; stop at the delimiter
        while True:
            # Determine if the script ends before the delimiter
            if used >= len(lines) or (used == len(lines) - 1 and lines[used] == ""):
                # Script ends first; stop
                raise ShellError("here-document '%s' has no end line" % heredoc["delimiter"])
            line = lines[used]
            used += 1
            check = line.lstrip("\t") if heredoc["strip"] else line
            # Determine if the line is the delimiter
            if check == heredoc["delimiter"]:
                # Line is the delimiter; the body is complete
                break
            body.append(check)
        heredoc["body"] = body
    return index + sum(len(line) + 1 for line in lines[:used])


def lex(text):
    """Return the tokens of a shell script as (kind, value, here-document) tuples.

    kind is "word", "op" or "nl". The delimiter word of a here-document
    carries a dict with its body.
    """
    # Control variables
    tokens = []
    pending = []
    index = 0
    # Iterate over the text; read one token at a time
    while index < len(text):
        char = text[index]
        # Determine if a backslash joins two lines
        if text.startswith("\\\n", index):
            index += 2
            continue
        # Determine if the character is blank space
        if char in " \t":
            index += 1
            continue
        # Determine if the line ends; here-document bodies start on the next line
        if char == "\n":
            tokens.append(("nl", "\n", None))
            index += 1
            # Determine if here-documents wait for their bodies
            if pending:
                # Read their bodies
                index = read_heredocs(text, index, pending)
                pending = []
            continue
        # Determine if a comment starts here (an unquoted # at the start of a word)
        if char == "#":
            end = text.find("\n", index)
            index = len(text) if end < 0 else end
            continue
        operator = next((op for op in OPERATORS if text.startswith(op, index)), None)
        # Determine if an operator starts here
        if operator:
            tokens.append(("op", operator, None))
            index += len(operator)
            continue
        word, quoted, index = read_word(text, index)
        # Determine if the word is a file descriptor number before a redirection, such as 2>
        if word.isdigit() and not quoted and text[index:index + 1] in ("<", ">"):
            continue
        # Determine if the word is a here-document delimiter
        if tokens and tokens[-1][:2] in (("op", "<<"), ("op", "<<-")):
            heredoc = {"delimiter": word, "quoted": quoted, "strip": tokens[-1][1] == "<<-",
                       "body": None}
            pending.append(heredoc)
            tokens.append(("word", word, heredoc))
            continue
        tokens.append(("word", word, None))
    # Determine if a here-document never got its body
    if pending:
        # Here-document has no body; stop
        raise ShellError("here-document '%s' has no end line" % pending[0]["delimiter"])
    return tokens


def split(tokens):
    """Split shell tokens into simple commands (a list of Command).

    Tracks if, while, until, for, case, { and ( blocks, so each command
    knows how deeply it's nested; depth 0 is the top level. Raises
    ShellError for an unbalanced or unexpected structure.
    """
    # Control variables
    commands = []
    stack = []
    branches = []
    current = None
    before = "start"
    state = None
    index = 0

    opened = [0]

    # open_block function; record the block a word opens, with a serial number, for each command's path
    def open_block(opener, branch):
        opened[0] += 1
        branches.append([opener, opened[0], branch])

    # finish function; close the current command
    def finish(after):
        nonlocal current
        # Determine if there is a command to close
        if current is not None and (current.words or current.redirs):
            current.after = after
            current.path = tuple(tuple(block) for block in branches)
            commands.append(current)
        current = None

    # Iterate over the tokens
    while index < len(tokens):
        kind, value, _heredoc = tokens[index]
        # Determine if the tokens are a for header or a case word; skip them up to "do" or "in"
        if state in ("for", "case"):
            # Determine if the header ends here
            if kind == "word" and ((state == "for" and value == "do" and tokens[index - 1][0] != "word")
                                   or (state == "case" and value == "in")):
                state = "pattern" if state == "case" else None
                before = value
            index += 1
            continue
        # Determine if a case pattern comes next; skip it up to ")"
        if state == "pattern":
            # Determine if the case ends here
            if kind == "word" and value == "esac":
                stack.pop()
                branches.pop()
                state = None
                before = "esac"
            # ElseIf determine if the pattern ends here
            elif kind == "op" and value == ")":
                state = None
                before = "start"
            index += 1
            continue
        # Determine if the token is a redirection; take its target too
        if kind == "op" and value in REDIRECTS:
            # Determine if no word follows
            if index + 1 >= len(tokens) or tokens[index + 1][0] != "word":
                # No target; stop
                raise ShellError("a '%s' redirection has no target" % value)
            # Determine if no command is open
            if current is None:
                # No command is open; open one
                current = Command(before, len(stack))
            current.redirs.append((value, tokens[index + 1][1], tokens[index + 1][2]))
            index += 2
            continue
        # Determine if the token ends a command
        if kind == "nl" or (kind == "op" and value in SEPARATORS):
            # Determine if a newline continues a list or pipeline (cmd &&<newline> cmd)
            if kind == "nl" and current is None and before in ("&&", "||", "|", "|&"):
                index += 1
                continue
            finish(value)
            before = value
            # Determine if a case branch ends; a pattern comes next
            if value in (";;", ";&", ";;&") and stack and stack[-1] == "case":
                state = "pattern"
            index += 1
            continue
        # Determine if the token opens a subshell or is part of a function definition
        if kind == "op" and value == "(":
            # Determine if it follows a word: name() { ... }
            if current is not None and current.words:
                # Determine if it's a function definition
                if index + 1 < len(tokens) and tokens[index + 1][:2] == ("op", ")"):
                    current.words.append("()")
                    finish("()")
                    before = "()"
                    index += 2
                    continue
                raise ShellError("unexpected '(' after '%s'" % current.words[0])
            stack.append("(")
            open_block("(", "body")
            current = None
            before = "("
            index += 1
            continue
        # Determine if the token closes a subshell
        if kind == "op" and value == ")":
            finish(")")
            # Determine if no subshell is open
            if not stack or stack[-1] != "(":
                # Nothing to close; stop
                raise ShellError("unbalanced ')'")
            stack.pop()
            branches.pop()
            before = ")"
            index += 1
            continue
        # Token is a word; determine if it starts a command, where keywords count
        if current is None or (not current.words and not current.redirs):
            negated = current is not None and current.negated
            # Determine if the word opens a compound command
            if value in ("if", "while", "until", "{"):
                stack.append(value)
                open_block(value, "body" if value == "{" else "cond")
                current = None
                before = value
                index += 1
                continue
            # Determine if the word opens a for, select or case command, whose header comes next
            if value in ("for", "select", "case"):
                stack.append("case" if value == "case" else "for")
                open_block(stack[-1], "body")
                state = "case" if value == "case" else "for"
                current = None
                index += 1
                continue
            # Determine if the word continues a compound command
            if value in ("then", "do", "else", "elif"):
                # Determine if a block is open; "then" after "elif" starts that elif's branch, not the if's
                if branches:
                    branches[-1][2] = "elif-then" if value == "then" and branches[-1][2] == "elif" else value
                current = None
                before = value
                index += 1
                continue
            # Determine if the word closes a compound command
            if value in CLOSERS:
                # Determine if it doesn't match the open one
                if not stack or stack[-1] not in CLOSERS[value]:
                    # Unbalanced; stop
                    raise ShellError("'%s' doesn't close an open block" % value)
                stack.pop()
                branches.pop()
                current = None
                before = value
                index += 1
                continue
            # Determine if the word negates the command
            if value == "!":
                current = Command(before, len(stack))
                current.negated = True
                index += 1
                continue
            # Determine if a [[ ... ]] test starts here; keep its operators as words
            if value == "[[":
                current = current or Command(before, len(stack))
                current.negated = negated
                # Iterate over the tokens up to the closing ]]
                while index < len(tokens) and tokens[index][1] != "]]":
                    current.words.append(tokens[index][1])
                    index += 1
                # Determine if the test never ends
                if index >= len(tokens):
                    # Test never ends; stop
                    raise ShellError("unterminated '[['")
                current.words.append("]]")
                index += 1
                continue
        # Determine if no command is open
        if current is None:
            # No command is open; open one
            current = Command(before, len(stack))
        current.words.append(value)
        index += 1
    finish("end")
    # Determine if a block is still open at the end
    if stack or state:
        # Block is open; stop
        raise ShellError("'%s' is never closed" % (stack[-1] if stack else state))
    return commands


def analyse(script):
    """Return (commands, error) for a script section; commands is None if it can't be read."""
    # Try to tokenize and split the script
    try:
        return split(lex(script_text(script))), None
    except ShellError as error:
        return None, str(error)


def effective(words):
    """Return the words of the command that really runs, without assignments and wrappers.

    For example "sudo chroot /mnt chage -d 0 root" gives "chage -d 0 root".
    """
    words = list(words)
    # Iterate while the command starts with an assignment or a wrapper; strip it
    while words:
        name = os.path.basename(words[0])
        # Determine if the word is a variable assignment
        if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", words[0]):
            # Word is an assignment; strip it
            words = words[1:]
            continue
        # Determine if the word is not a wrapper
        if name not in WRAPPERS:
            # Word is the command; stop
            break
        words = words[1:]
        # Strip the wrapper's options and assignments
        while words and (words[0].startswith("-") or re.match(r"^[A-Za-z_]\w*=", words[0])):
            words = words[1:]
        # Determine if the wrapper takes an argument before the command
        if name in ("chroot", "timeout") and words:
            # Strip the argument (the new root, or the time limit)
            words = words[1:]
    return words


def base(words):
    """Return the command name without its directory, or ""."""
    return os.path.basename(words[0]) if words else ""


def errexit_change(words):
    """Return True if the command turns errexit on, False if off, None if neither.

    words are the command without wrappers (see effective), so "command set
    +e" counts; options stop at "--" or the first argument, so "set -- -e"
    only sets the positional parameters.
    """
    # Determine if the command isn't "set"
    if base(words) != "set":
        # Command is something else; no change
        return None
    result = None
    index = 1
    # Iterate over the options; the last one about errexit wins
    while index < len(words):
        word = words[index]
        # Determine if the options end here
        if word in ("--", "-") or not word.startswith(("-", "+")):
            break
        # Determine if the option takes a name, such as -o errexit
        if word in ("-o", "+o"):
            # Determine if the name is errexit
            if index + 1 < len(words) and words[index + 1] == "errexit":
                result = word == "-o"
            index += 2
            continue
        if re.match(r"^-[a-zA-Z]*e[a-zA-Z]*$", word):
            result = True
        elif re.match(r"^\+[a-zA-Z]*e[a-zA-Z]*$", word):
            result = False
        index += 1
    return result


def is_expiry(words, name):
    """Return True if the command is "chage -d 0 <name>" (or --lastday 0)."""
    return base(words) == "chage" and words[1:] in (["-d", "0", name], ["-d0", name],
                                                    ["--lastday", "0", name],
                                                    ["--lastday=0", name])


def password_setter(words):
    """Return a label if the command sets, removes or unlocks a password, else None."""
    name = base(words)
    # Determine if the command is chpasswd or newusers
    if name in ("chpasswd", "newusers"):
        # Command sets passwords; return its name
        return name
    # Iterate over the options; long ones, and clusters of short ones such as -pHASH
    for option in words[1:]:
        # Determine if passwd sets (--stdin), removes (-d) or unlocks (-u) a password
        if name == "passwd" and (option in ("--stdin", "--delete", "--unlock")
                                 or re.match(r"^-[a-zA-Z]*[du]", option)):
            return "passwd " + option
        # Determine if useradd or usermod sets a password (-p)
        if name in ("useradd", "usermod") and re.match(r"^(--password\b|-[a-zA-Z]*p)", option):
            return "%s %s" % (name, option)
        # Determine if usermod unlocks a password (-U)
        if name == "usermod" and re.match(r"^(--unlock$|-[a-zA-Z]*U)", option):
            return "usermod " + option
    return None


def is_key_section(script):
    """Return True if the script is a %post --nochroot that reads the ISO's key file."""
    return script.type == KS_SCRIPT_POST and not script.inChroot and KEY_FILE in script_text(script)


def is_key_check(words):
    """Return True for the test that authorized_keys now ends with the ISO's keys: test "$(tail -c ... authorized_keys)" = "$(cat ...)"."""
    return (len(words) == 4 and words[0] == "test" and words[2] == "=" and "tail -c" in words[1]
            and "authorized_keys" in words[1] and words[3].startswith("$(cat "))


def key_exempt(commands):
    """Return the ids of a key section's lock and un-expiry, if each is where its failure can't leave the published password in use.

    Each must appear exactly once in the section, unconditionally (not
    negated, not joined with &&, || or |), as a statement of the then-branch
    of the section's first top-level "if test -s ...", after an equally
    plain test that authorized_keys ends with the ISO's keys. Anywhere else
    it gets no exemption, so the policy checks fail it.
    """
    # Control variable
    exempt = set()
    conditions = [c for c in commands if len(c.path) == 1 and c.path[0][0] == "if" and c.path[0][2] == "cond"
                  and c.words[:2] == ["test", "-s"]]
    # Determine if there's no key "if"
    if not conditions:
        return exempt
    branch = ((conditions[0].path[0][0], conditions[0].path[0][1], "then"),)

    # plain function; return whether a command is an unconditional statement of the key branch
    def plain(command):
        return (command.path == branch and not command.negated and command.before in PLAIN + ("then",)
                and command.after in PLAIN)

    checks = [n for n, c in enumerate(commands) if plain(c) and is_key_check(c.words)]
    # Iterate over the lock and the un-expiry; exempt each that is alone, plain and after the check
    for words in (KEY_LOCK, KEY_UNEXPIRE):
        found = [n for n, c in enumerate(commands) if c.words == words]
        # Determine if it appears once, plainly, after the check
        if len(found) == 1 and checks and found[0] > checks[0] and plain(commands[found[0]]):
            exempt.add(id(commands[found[0]]))
    return exempt


def later_problems(name, commands, scripts):
    """Return the problems with commands that run after the chage of an account.

    commands are the rest of the chage's script; scripts are the later %post
    sections as (script, commands, error).
    """
    # Control variable
    found = []
    # Iterate over the later scripts; add their commands, or fail those the checks can't read
    for script, script_commands, error in scripts:
        # Determine if the script can't be read
        if script_commands is None:
            found.append("policy: %s runs after 'chage -d 0 %s' and can't be checked (%s)"
                         % (describe(script), name, error or "not a shell script"))
        # ElseIf determine if it's root's key section; its lock and un-expiry are allowed where key_exempt finds them, and check_lab_key runs them
        elif name == "root" and is_key_section(script):
            exempt = key_exempt(script_commands)
            commands = commands + [c for c in script_commands if id(c) not in exempt]
        else:
            commands = commands + script_commands
    # Iterate over the later commands; anything that could undo the expiry fails
    for command in commands:
        words = effective(command.words)
        # Determine if a word runs a password or ageing command (also through find -exec and the like)
        if [w for w in words if os.path.basename(w) in AGEING and "/etc/" not in w]:
            found.append("policy: '%s' after 'chage -d 0 %s' could change or undo the expiry"
                         % (command.text(), name))
        # ElseIf determine if the command touches the shadow file
        elif command.mentions(r"/etc/g?shadow"):
            found.append("policy: '%s' after 'chage -d 0 %s' touches the shadow file"
                         % (command.text(), name))
        # ElseIf determine if the command runs code the checks can't read
        elif base(words) in RUNNERS:
            found.append("policy: '%s' after 'chage -d 0 %s' runs code the checks can't read"
                         % (command.text(), name))
    return found


def chage_problems(name, posts):
    """Return the problems with how the kickstart expires an account's password.

    posts are the %post sections as (script, commands, error). The expiry
    counts only from a top-level "chage -d 0 <name>" in a chroot %post run by
    bash or sh, with --erroronfail; it must be the last command or come
    after "set -e" (with no "set +e" at any depth in between); no exit may
    come before it; and nothing after it may change passwords or ageing.
    """
    # Control variable; stays None until a chage is found
    problems = None
    # Iterate over the %post sections; check the chroot ones run by bash or sh
    for position, (script, commands, _error) in enumerate(posts):
        # Determine if the section is something else, or can't be read
        if not script.inChroot or shell_of(script.interp) == "skip" or commands is None:
            # Section can't hold the expiry; skip it
            continue
        # Control variables
        errexit = False
        exited = None
        # Iterate over the commands; find the chage
        for index, command in enumerate(commands):
            words = effective(command.words)
            change = errexit_change(words)
            # Determine if the command turns errexit off (at any depth) or on (at the top level)
            if change is False or (change and command.depth == 0):
                errexit = change
            # Determine if the command ends the script ("exec" with no command only redirects)
            if base(words) in EXITS and (base(words) != "exec" or len(words) > 1):
                exited = exited or command.text()
            # Determine if the command is not this account's chage
            if not is_expiry(words, name):
                # Command is something else; skip it
                continue
            # Found the chage; check that its failure would fail the install
            found = []
            # Determine if the section lacks --erroronfail
            if not script.errorOnFail:
                found.append("policy: the %%post with 'chage -d 0 %s' has no --erroronfail" % name)
            # Determine if it's nested, negated, run in the background or joined with &&, || or |
            if (command.depth > 0 or command.negated or command.before not in PLAIN
                    or command.after not in PLAIN):
                found.append("policy: 'chage -d 0 %s' is nested in a block or joined with &&, ||, | "
                             "or &, so its failure could be hidden" % name)
            # ElseIf determine if a later command could hide a failed chage
            elif not errexit and index != len(commands) - 1:
                found.append("policy: 'chage -d 0 %s' isn't the last command and 'set -e' isn't "
                             "in effect before it" % name)
            # Determine if an exit comes before the chage
            if exited:
                found.append("policy: '%s' comes before 'chage -d 0 %s' and could skip it"
                             % (exited, name))
            found.extend(later_problems(name, commands[index + 1:], posts[position + 1:]))
            # Determine if this chage is good
            if not found:
                # Chage is good; no problems
                return []
            # Chage has problems; keep the first ones found and look for a better chage
            problems = problems or found
    # Determine if no chage was found at all
    if problems is None:
        # No chage found; report it
        return ["policy: account '%s' has a password but no chroot bash or sh %%post has a "
                "top-level 'chage -d 0 %s'" % (name, name)]
    return problems


def header_lines(lines):
    """Return the leading comment lines (the header)."""
    result = []
    # Iterate over the lines until the first one that isn't a comment
    for line in lines:
        if not line.startswith("#"):
            break
        result.append(line)
    return result


def header_field(lines, name):
    """Return the value of a "# Name : value" header line, or None."""
    # Iterate over the header lines; return the first that names the field
    for line in header_lines(lines):
        match = re.match(r"^#\s*" + re.escape(name) + r"\s*:\s*(.*?)\s*$", line, re.IGNORECASE)
        if match:
            return match.group(1)
    return None


def is_lab(path, lines):
    """Return True if the kickstart is (or is a copy of) an OZO Linux Lab VM file.

    A lab file is one whose file name or header URL starts with LAB_PREFIX,
    or whose first header line names the OZO Linux Lab.
    """
    url = os.path.basename(header_field(lines, "URL") or "")
    header = header_lines(lines)
    first = header[0] if header else ""
    return (os.path.basename(path).startswith(LAB_PREFIX) or url.startswith(LAB_PREFIX)
            or "ozo linux lab" in first.lower())


def check_url(path, lines, failures):
    """A guest's header names its published URL, and every inst.ks= in it agrees; a lab file's names no web server."""
    # Determine if the file is a lab file, which is built into an ISO and never published
    if is_lab(path, lines):
        # Iterate over the header lines; none may send anyone to the web server
        for line in header_lines(lines):
            # Determine if the line names the web server or a URL to boot from
            if "repositories.onezeroone.dev" in line or re.match(r"^#\s*URL\s*:", line, re.IGNORECASE):
                failures.append("url: a lab kickstart isn't published, but its header has %r" % line.strip())
        return
    url = header_field(lines, "URL")
    expected = PUBLISH_URL + os.path.basename(path)
    # Determine if the header URL is wrong or missing
    if url != expected:
        failures.append("url: the header URL is %r, expected '%s'" % (url, expected))
    # Iterate over the inst.ks= values in the header; each must be the header URL
    for line in header_lines(lines):
        for value in re.findall(r"\binst\.ks=(\S+)", line):
            if value != url:
                failures.append("url: the header's inst.ks=%s differs from the header URL" % value)


def heredoc_writes(scripts, pattern):
    """Return (command, path, here-document, operator) for each "cat > path <<'EOF'" whose path matches."""
    writes = []
    # Iterate over the readable scripts and their commands
    for _script, commands, _error in scripts:
        for command in commands or []:
            targets = [(op, t) for op, t, _ in command.redirs if op in WRITES and re.search(pattern, t)]
            heredocs = [h for op, _, h in command.redirs if op in ("<<", "<<-")]
            # Determine if the command is cat writing one matching file from one here-document
            if effective(command.words) == ["cat"] and len(targets) == 1 and len(heredocs) == 1:
                writes.append((command, targets[0][1], heredocs[0], targets[0][0]))
    return writes


def other_touches(scripts, pattern, allowed):
    """Return the commands that mention the pattern, other than those in allowed."""
    # Iterate over the readable scripts and their commands; keep those that mention the pattern
    return [c for _s, commands, _e in scripts for c in commands or []
            if c.mentions(pattern) and c not in allowed]


def check_ssh(handler, scripts, passwords, failures):
    """SSH accepts keys only and root by key only; if passwords is true, a user may log in with a password.

    passwords is true only for a file opted in by name in PASSWORD_SSH.
    Every drop-in is checked either way, so an opted-in file can't let root
    in with a password, or anyone in with an empty one.
    """
    # Determine if rootpw --allow-ssh adds Anaconda's own "PermitRootLogin yes" drop-in
    if getattr(handler.rootpw, "allow_ssh", False):
        failures.append("ssh: rootpw --allow-ssh lets root log in over SSH with a password")
    writes = heredoc_writes(scripts, r"^/etc/ssh/sshd_config\.d/[^/]+\.conf$")
    paths = [w[1] for w in writes]
    # Iterate over the other commands that touch the SSH configuration
    for command in other_touches(scripts, r"etc/ssh|sshd_config", [w[0] for w in writes]):
        words = effective(command.words)
        targets = [w for w in words[1:] if not w.startswith("-")]
        # chmod and chown take a mode or owner first
        files = targets[1:] if base(words) in ("chmod", "chown") else targets
        # Determine if the command only sets a drop-in's permissions or label, or creates the folder
        if ((base(words) in ("chmod", "chown", "restorecon") and files and all(f in paths for f in files))
                or (base(words) == "mkdir" and targets == ["/etc/ssh/sshd_config.d"])):
            continue
        failures.append("ssh: '%s' changes the SSH server configuration outside the checked "
                        "drop-in" % command.text())
    # Iterate over the sections that aren't shell scripts; the checks can't read what they do to SSH
    for script, _commands, _error in scripts:
        if shell_of(script.interp) == "skip" and re.search(r"etc/ssh|sshd_config", script_text(script)):
            failures.append("ssh: %s names the SSH server configuration, but the checks can't read "
                            "%s" % (describe(script), script.interp))
    # Determine if no drop-in is written, and one is needed
    if not writes and not passwords:
        failures.append("ssh: no %post writes a /etc/ssh/sshd_config.d/*.conf drop-in with "
                        "cat > file <<'EOF'")
        return
    # Collect each keyword's first value, because sshd uses the first one it reads
    settings = {}
    # Iterate over the drop-ins in the order sshd reads them
    for _command, path, heredoc, operator in sorted(writes, key=lambda w: w[1]):
        name = os.path.basename(path)
        # Determine if the drop-in is read after the distribution's own
        if name >= "50-redhat.conf":
            failures.append("ssh: %s sorts after 50-redhat.conf; name it 10-... so sshd reads it "
                            "first" % name)
        # Determine if the drop-in is appended to, or its text is expanded by the shell
        if operator != ">" or not heredoc["quoted"]:
            failures.append("ssh: write %s with cat > file <<'EOF' (quoted delimiter, no >>)" % path)
        # Iterate over the lines; keep the first value of each keyword
        for line in heredoc["body"]:
            fields = re.split(r"[\s=]+", line.strip(), maxsplit=1)
            # Determine if the line is blank or a comment
            if not fields[0] or fields[0].startswith("#"):
                continue
            keyword = fields[0].lower()
            # Determine if the line starts a Match block or includes a file, which the checks can't follow
            if keyword in ("match", "include"):
                failures.append("ssh: %s has a %s line, which the checks can't follow; keep the "
                                "drop-in to plain settings" % (path, fields[0]))
                continue
            # Treat the deprecated alias as the keyword it stands for
            if keyword == "challengeresponseauthentication":
                keyword = "kbdinteractiveauthentication"
            settings.setdefault(keyword, (fields[1] if len(fields) > 1 else "").strip().lower())
    # Iterate over the settings: (keyword, safe values, whether sshd's default is safe enough)
    either = ("yes", "no") if passwords else ("no",)
    for keyword, allowed, optional in (
            ("PermitRootLogin", ("prohibit-password", "without-password", "no"), passwords),
            ("PasswordAuthentication", either, passwords),
            ("KbdInteractiveAuthentication", either, passwords),
            ("PermitEmptyPasswords", ("no",), True)):
        value = settings.get(keyword.lower())
        # Determine if the setting is missing but optional
        if value is None and optional:
            continue
        # Determine if the setting is missing or unsafe
        if value not in allowed:
            failures.append("ssh: the drop-ins set %s to %r, expected %s"
                            % (keyword, value, " or ".join(allowed)))


def check_errexit(posts, failures):
    """Every shell %post with more than one command stops at the first that fails.

    Without a top-level "set -e" before its other commands, --erroronfail
    sees only the last command's result.
    """
    # Iterate over the %post sections; check the shell ones that can be read
    for script, commands, _error in posts:
        changes = [errexit_change(effective(c.words)) for c in commands or []]
        others = [n for n, change in enumerate(changes) if change is None]
        # Determine if the section has one command or none, so its result is the section's
        if len(others) < 2:
            continue
        # Determine if errexit isn't on before the first other command, or is turned off at any depth
        on = [n for n, change in enumerate(changes) if change and commands[n].depth == 0]
        if not on or on[0] > others[0] or False in changes:
            failures.append("errexit: %s has several commands but doesn't keep 'set -e' on from the "
                            "start, so --erroronfail sees only the last one fail" % describe(script))


def check_updates_reboot(scripts, failures):
    """No script turns on dnf-automatic's reboots (every kickstart)."""
    # Iterate over the scripts, here-document text included
    for script, _commands, _error in scripts:
        match = re.search(r"\b(when-changed|when-needed)\b", script_text(script))
        # Determine if the text sets a reboot mode other than never
        if match:
            failures.append("updates: %s sets dnf-automatic's reboot to '%s'; it must be 'never'"
                            % (describe(script), match.group(1)))


def read_ini(path, body, failures):
    """Return {section: {key: value}} for an INI file's lines; report keys set twice."""
    # Control variables
    sections = {}
    section = None
    # Iterate over the lines; collect each section's keys
    for line in body:
        text = line.strip()
        # Determine if the line is blank or a comment
        if not text or text[0] in "#;":
            continue
        match = re.match(r"^\[(.+)\]$", text)
        # Determine if the line starts a section
        if match:
            section = match.group(1).strip()
            sections.setdefault(section, {})
            continue
        key, _sep, value = text.partition("=")
        key = key.strip()
        # Determine if the key is set twice, or outside a section
        if section is None or key in sections[section]:
            failures.append("updates: %s sets '%s' twice or outside a section" % (path, key))
            continue
        sections[section][key] = value.strip()
    return sections


def check_updates(handler, scripts, failures):
    """dnf-automatic applies every update daily and never reboots (lab VM)."""
    # Determine if dnf-automatic isn't installed
    if "dnf-automatic" not in handler.packages.packageList:
        failures.append("updates: %packages lacks dnf-automatic")
    writes = heredoc_writes(scripts, r"^/etc/dnf/automatic\.conf$")
    # Control variable; the dnf-automatic units enabled at the top level
    enabled = [u for u in handler.services.enabled if u.startswith("dnf-automatic")]
    # Iterate over the other commands that touch dnf-automatic or its configuration
    for command in other_touches(scripts, r"dnf/automatic|automatic\.conf|dnf-automatic",
                                 [w[0] for w in writes]):
        words = effective(command.words)
        units = [w for w in words if w.startswith("dnf-automatic")]
        # Determine if the command enables dnf-automatic units at the top level
        if (base(words) == "systemctl" and "enable" in words and units and command.depth == 0
                and command.before in PLAIN and command.after in PLAIN):
            enabled.extend(units)
            continue
        # Determine if the command only sets the file's permissions or SELinux label
        if base(words) in ("chmod", "chown", "restorecon") and words[-1] == "/etc/dnf/automatic.conf":
            continue
        failures.append("updates: '%s' changes dnf-automatic outside the checked "
                        "/etc/dnf/automatic.conf and top-level 'systemctl enable'" % command.text())
    # Iterate over the dnf-automatic units turned off by the services command
    for unit in [u for u in handler.services.disabled if u.startswith("dnf-automatic")]:
        failures.append("updates: services --disabled turns off %s" % unit)
    # Iterate over the enabled units; only the timers that apply updates are right
    for unit in enabled:
        if unit not in ("dnf-automatic.timer", "dnf-automatic-install.timer"):
            failures.append("updates: %s is enabled, which doesn't apply updates; enable "
                            "dnf-automatic.timer" % unit)
    # Determine if no timer that applies updates is enabled
    if not set(enabled) & {"dnf-automatic.timer", "dnf-automatic-install.timer"}:
        failures.append("updates: nothing enables dnf-automatic.timer (a top-level 'systemctl "
                        "enable' or the services command)")
    # Determine if the configuration isn't written exactly once
    if len(writes) != 1:
        failures.append("updates: /etc/dnf/automatic.conf is written %d times with cat > file "
                        "<<'EOF', expected once" % len(writes))
        return
    _command, path, heredoc, operator = writes[0]
    # Determine if the file is appended to, or its text is expanded by the shell
    if operator != ">" or not heredoc["quoted"]:
        failures.append("updates: write %s with cat > file <<'EOF' (quoted delimiter, no >>)" % path)
    sections = read_ini(path, heredoc["body"], failures)
    commands = sections.get("commands", {})
    # Determine if updates aren't applied
    if commands.get("apply_updates", "").lower() not in ("1", "yes", "true", "on"):
        failures.append("updates: [commands] apply_updates is %r, expected 'yes'"
                        % commands.get("apply_updates"))
    # Determine if only some updates are applied
    if commands.get("upgrade_type") != "default":
        failures.append("updates: [commands] upgrade_type is %r, expected 'default' (every "
                        "update, not only security ones)" % commands.get("upgrade_type"))
    # Determine if reboots aren't explicitly off
    if commands.get("reboot") != "never":
        failures.append("updates: [commands] reboot is %r, expected 'never'" % commands.get("reboot"))
    # Iterate over the [base] keys that keep packages from updating
    for key in [k for k in sections.get("base", {}) if k in ("exclude", "excludepkgs")]:
        failures.append("updates: [base] %s keeps some packages from updating" % key)


def heredoc_files(scripts, pattern):
    """Return [(path, lines)] for the files the "cat > path <<'EOF'" writes make, sorted by file name, or None if one isn't plain.

    A later write of the same path replaces the earlier one, as ">" does.
    The list is sorted by file name, because MariaDB's !includedir and
    modprobe read a folder's files in that order and the last value wins.
    A write that appends, whose delimiter isn't quoted (so the shell expands
    its text), or that isn't a plain top-level command (it's in an if, a
    loop, a function or a list with &&, || or |, so it may not run) counts
    as not plain, because the checks can't vouch for what lands in the file.
    """
    files = {}
    # Iterate over the matching here-document writes, in script order
    for command, path, heredoc, operator in heredoc_writes(scripts, pattern):
        # Determine if the write appends, its text is expanded, or it may not run
        if operator != ">" or not heredoc["quoted"] or not top_level(command):
            return None
        files[path] = [line.strip() for line in heredoc["body"]]
    return sorted(files.items(), key=lambda item: (os.path.basename(item[0]), item[0]))


def heredoc_lines(scripts, pattern):
    """Return the lines of every "cat > path <<'EOF'" whose path matches, in reading order, or None if one isn't plain."""
    files = heredoc_files(scripts, pattern)
    # Determine if a write isn't plain
    if files is None:
        return None
    return [line for _path, lines in files for line in lines]


def top_level(command):
    """Return True if the command runs unconditionally: at the top level, not negated, and not joined with &&, ||, | or &."""
    return command.depth == 0 and not command.negated and command.before in PLAIN and command.after in PLAIN


def package_name(word):
    """Return a package argument without its architecture or version (zfs.x86_64 gives zfs; mariadb-server-10.11.19 gives mariadb-server)."""
    word = re.sub(r"\.(x86_64|noarch|i686|aarch64|ppc64le|s390x|src)$", "", word)
    return re.sub(r"-[0-9][0-9.:_-]*(-[^-]+)?$", "", word)


# dnf and yum subcommands that install packages
DNF_INSTALLS = ("install", "localinstall", "reinstall", "upgrade", "update", "downgrade", "install-n", "install-na", "install-nevra")


def installs_package(handler, scripts, names):
    """Return True if %packages or a dnf or yum install in a script installs one of the named packages (any architecture or version)."""
    names = (names,) if isinstance(names, str) else names
    # Determine if %packages lists one of the packages
    if any(package_name(package) in names for package in handler.packages.packageList):
        return True
    # Iterate over the readable scripts and their commands
    for _script, commands, _error in scripts:
        for command in commands or []:
            words = effective(command.words)
            # Determine if the command is a dnf or yum install that names one of the packages
            if base(words) in ("dnf", "yum") and set(words) & set(DNF_INSTALLS) \
                    and any(package_name(word) in names for word in words):
                return True
    return False


# The packages that install OpenZFS on EL: the utilities and either kind of module
ZFS_PACKAGES = ("zfs", "zfs-dkms", "kmod-zfs")


def installs_zfs(handler, scripts):
    """Return True if %packages or a dnf or yum install in a script installs OpenZFS."""
    return installs_package(handler, scripts, ZFS_PACKAGES)


# The option groups the MariaDB server reads (MariaDB's "Configuring MariaDB with Option Files"); a
# versioned group such as [mariadb-10.11] is read only by that series, and [client], [mysql] and the
# like only by clients
MARIADB_SERVER_GROUP = re.compile(r"^(mysqld|server|mariadb|mariadbd)(-([0-9][0-9.]*))?$|^(client-server|galera)$")
# The MariaDB series AlmaLinux 10 ships (mariadb-server 10.11.19, 2026-12-08); a localhost address in another
# series' group doesn't count, because this server never reads it
MARIADB_SERIES = "10.11"
LOCALHOST = ("127.0.0.1", "localhost", "::1")


def mariadb_bind_address(lines):
    """Return the bind-address the MariaDB server ends up with from option-file lines in reading order, or None.

    An option may carry the loose- prefix, use _ for -, or be shortened to
    an unambiguous prefix (bind=), as MariaDB allows. An address other than
    localhost counts in any server group, so the check fails closed.
    """
    # Control variables
    group = None
    address = None
    # Iterate over the lines; the last bind-address in a server group wins
    for line in lines:
        # Determine if the line is blank or a comment
        if not line or line[0] in "#;":
            continue
        match = re.match(r"^\[(.+)\]$", line)
        # Determine if the line starts a group
        if match:
            group = MARIADB_SERVER_GROUP.match(match.group(1).strip().lower())
            continue
        key, _sep, value = line.partition("=")
        key = re.sub(r"^loose-", "", key.strip().replace("_", "-").lower())
        value = value.strip().strip("'\"")
        # Determine if the line sets bind-address (or a prefix of it) in a group the server reads
        if group and key.startswith("bind") and "bind-address".startswith(key):
            # Determine if a localhost address is in another series' group, which the server doesn't read
            if group.group(3) and group.group(3) != MARIADB_SERIES and value in LOCALHOST:
                continue
            address = value
    return address


# OpenZFS ignores a zfs_arc_max below 64 MiB (zfs(4), OpenZFS 2.2)
ARC_FLOOR = 67108864


def zfs_arc_max(lines):
    """Return the zfs_arc_max that modprobe ends up passing from lines in reading order, or None."""
    value = None
    # Iterate over the "options zfs" lines; the last zfs_arc_max wins
    for line in lines:
        words = line.split()
        # Determine if the line sets options for zfs
        if words[:2] == ["options", "zfs"]:
            for word in words[2:]:
                # Determine if the word sets zfs_arc_max
                if word.startswith("zfs_arc_max="):
                    value = word.partition("=")[2]
    return value


def arc_ok(value):
    """Return True if a zfs_arc_max value is a whole number of bytes that OpenZFS honours (at least 64 MiB)."""
    return bool(re.match(r"^[1-9][0-9]*$", value or "")) and int(value) >= ARC_FLOOR


def check_lab_pins(scripts, failures):
    """Downloads are pinned: hash-checked packages, signed repository metadata, git clones at a commit (lab VM)."""
    # Iterate over the readable scripts and their commands
    for _script, commands, _error in scripts:
        # Control variables; where each downloaded file was saved, and if errexit is on
        downloads = {}
        errexit = False
        commands = commands or []
        # Iterate over the commands; check each download, install and repository change
        for index, command in enumerate(commands):
            words = effective(command.words)
            name = base(words)
            change = errexit_change(words)
            # Determine if the command turns errexit off (at any depth) or on (at the top level)
            if change is False or (change and command.depth == 0):
                errexit = change
            # Iterate over the words and here-document bodies; nothing may turn signature checks off
            for text in command.words + [line for _o, _t, h in command.redirs if h for line in h["body"]]:
                # Determine if the text turns a signature check off
                if re.search(r"--no-?gpgchecks?\b|gpgcheck\s*=\s*(0|false|no|off|disabled)\b", text, re.I):
                    failures.append("pin: '%s' turns a signature check off (gpgcheck, repo_gpgcheck or "
                                    "--nogpgcheck)" % command.text())
                    break
            # Determine if the command is curl or wget; remember where it saves
            if name in ("curl", "wget"):
                targets = [words[i + 1] for i, w in enumerate(words[:-1]) if w in ("-o", "--output", "-O", "--output-document")]
                targets += [t for op, t, _ in command.redirs if op in WRITES]
                for target in targets:
                    downloads[target] = index
            # Determine if the command names a package URL (rpm takes one with no check, dnf one with localpkg_gpgcheck off)
            urls = [w for w in words if re.match(r"^(https?|ftp)://", w)]
            if (name == "rpm" and urls) or (name in ("dnf", "yum") and set(words) & set(DNF_INSTALLS) and urls):
                failures.append("pin: '%s' installs a package from a URL with no signature or hash check; "
                                "download it, check its SHA-256 with sha256sum -c, then install the file"
                                % command.text())
                continue
            # Determine if the command installs local package files (dnf, yum or rpm)
            installs = name in ("dnf", "yum") and set(words) & set(DNF_INSTALLS) \
                or name == "rpm" and any(re.match(r"^-[iUF]", w) or w in ("--install", "--upgrade", "--freshen") for w in words)
            if not installs:
                continue
            # Iterate over the local files it installs: a downloaded file or any .rpm path
            for path in [w for w in words[1:] if w in downloads or (w.endswith(".rpm") and not w.startswith("-"))]:
                # Determine if the install is checked by a top-level "echo '<sha256>  <path>' | sha256sum -c" after the download
                checked = False
                for j in range(downloads.get(path, -1) + 1, index):
                    check, echo = commands[j], commands[j - 1] if j else None
                    check_words = effective(check.words)
                    if (base(check_words) == "sha256sum" and ("-c" in check_words or "--check" in check_words)
                            and check.depth == 0 and not check.negated and check.before == "|" and check.after in PLAIN
                            and echo is not None and echo.depth == 0 and echo.before in PLAIN and echo.after == "|"
                            and effective(echo.words)[:1] == ["echo"] and len(effective(echo.words)) == 2
                            and re.match(r"^[0-9a-f]{64} [ *]%s$" % re.escape(path), effective(echo.words)[1])):
                        checked = True
                # Determine if the file isn't checked, the install may not run, or errexit is off
                if not checked or not top_level(command) or not errexit:
                    failures.append("pin: '%s' installs %s without a top-level \"echo '<sha256>  %s' | sha256sum -c\" "
                                    "after it's downloaded, with set -e in effect" % (command.text(), path, path))
    # Iterate over the scripts again; a zfs-kmod repository needs repo_gpgcheck before anything is installed from it
    for _script, commands, _error in scripts:
        commands = commands or []
        enabled = [i for i, c in enumerate(commands) if base(effective(c.words)) in ("dnf", "yum")
                   and ("zfs-kmod" in effective(c.words) and set(effective(c.words)) & {"--set-enabled", "--enable"}
                        or any(re.match(r"^--setopt=zfs-kmod\.enabled=(1|true|yes|on)$", w, re.I) for w in c.words))]
        # Determine if the repository isn't enabled here
        if not enabled:
            continue
        later_installs = [i for i, c in enumerate(commands) if i > enabled[0]
                          and base(effective(c.words)) in ("dnf", "yum") and set(effective(c.words)) & set(DNF_INSTALLS)]
        stop = later_installs[0] if later_installs else len(commands)
        # Determine if no top-level command saves repo_gpgcheck=1 for zfs-kmod between enabling it and installing
        if not any(top_level(c) and base(effective(c.words)) == "dnf"
                   and {"config-manager", "--save", "--setopt=zfs-kmod.repo_gpgcheck=1"} <= set(effective(c.words))
                   for c in commands[enabled[0] + 1:stop]):
            failures.append("pin: zfs-kmod is enabled, but no top-level 'dnf config-manager --save "
                            "--setopt=zfs-kmod.repo_gpgcheck=1' follows it before the next install, so its "
                            "plain-HTTP metadata isn't checked")
    # Iterate over the scripts again; every git clone goes through clone_pinned with a commit
    for _script, commands, _error in scripts:
        commands = commands or []
        definitions = [i for i, c in enumerate(commands) if c.depth == 0 and c.words == ["clone_pinned", "()"]]
        body = set()
        # Iterate over the definitions; collect their bodies (the deeper commands that follow)
        for start in definitions:
            end = start + 1
            while end < len(commands) and commands[end].depth > 0:
                body.add(end)
                end += 1
        # Iterate over the commands; check each clone and each call
        for index, command in enumerate(commands):
            words = effective(command.words)
            # Determine if the command is a git clone outside clone_pinned
            if base(words) == "git" and "clone" in words and index not in body:
                failures.append("pin: '%s' clones outside clone_pinned, so its commit isn't checked" % command.text())
            # Determine if the command calls clone_pinned
            if words[:1] == ["clone_pinned"] and words != ["clone_pinned", "()"]:
                # Determine if the call may not run or doesn't pin a full commit
                if not top_level(command) or len(words) != 4 or not re.match(r"^[0-9a-f]{40}$", words[3]):
                    failures.append("pin: '%s' isn't a top-level 'clone_pinned <name> <tag> <40-hex commit>'"
                                    % command.text())
        # Determine if clone_pinned is used here but not defined once
        if (body or any(effective(c.words)[:1] == ["clone_pinned"] for c in commands)) and len(definitions) != 1:
            failures.append("pin: clone_pinned is defined %d times, expected once" % len(definitions))
            continue
        # Determine if the body compares the clone's HEAD with the commit and then fails
        body = sorted(body)
        good = False
        for position, index in enumerate(body):
            test = commands[index]
            # Determine if the command is an if test of "$(... rev-parse HEAD)" != "$3"
            if test.before in ("if", "elif") and effective(test.words)[:1] in (["["], ["test"], ["[["]) \
                    and "!=" in test.words and "$3" in test.words \
                    and any(re.search(r"\brev-parse\s+HEAD\b", w) for w in test.words):
                # Iterate over the commands in its branch; one must fail
                for later in body[position + 1:]:
                    branch = commands[later]
                    # Determine if the branch has ended
                    if branch.depth < test.depth:
                        break
                    words = effective(branch.words)
                    # Determine if the command fails: false, or exit or return with a non-zero status
                    if branch.depth == test.depth and top_branch(branch) and (
                            words == ["false"] or (base(words) in ("exit", "return") and len(words) == 2
                                                   and re.match(r"^[1-9][0-9]*$", words[1]))):
                        good = True
        # Determine if clone_pinned exists without a HEAD comparison followed by a failing command
        if definitions and not good:
            failures.append("pin: clone_pinned doesn't compare 'git rev-parse HEAD' with \"$3\" in an if "
                            "and then run a failing command (false), so a moved tag wouldn't stop %post")


def top_branch(command):
    """Return True if a command in an if branch runs unconditionally within it (not negated or joined with &&, ||, | or &)."""
    return not command.negated and command.before in PLAIN + ("then", "else") and command.after in PLAIN


def check_lab_tooling(handler, scripts, failures):
    """The lab VM's clock, MariaDB and ZFS settings, and its pinned downloads (lab VM; lab improvements plan)."""
    # Determine if the hardware clock is kept in local time; Hyper-V's virtual RTC reads UTC
    if not getattr(handler.timezone, "isUtc", False):
        failures.append("rtc: the timezone command lacks --utc, so the system reads the hardware "
                        "clock as local time (timedatectl warns; Hyper-V's RTC reads UTC)")
    # Determine if MariaDB is installed (by %packages or dnf); it must listen on localhost only
    if installs_package(handler, scripts, "mariadb-server"):
        lines = heredoc_lines(scripts, r"^/etc/my\.cnf\.d/[^/]+\.cnf$")
        address = mariadb_bind_address(lines or [])
        # Determine if the plain configuration writes don't leave a localhost bind-address in a server group
        if lines is None or address not in LOCALHOST:
            failures.append("mariadb: mariadb-server is installed, but no cat > /etc/my.cnf.d/*.cnf "
                            "<<'EOF' (top-level) sets bind-address=127.0.0.1 under [mysqld], [server], [mariadb] or "
                            "[mariadbd] as the last value read (got %r), so MariaDB would listen on every "
                            "address" % address)
    check_lab_pins(scripts, failures)
    # Determine if ZFS is installed; its ARC must be capped and the module loaded at boot
    if installs_zfs(handler, scripts):
        options = heredoc_lines(scripts, r"^/etc/modprobe\.d/[^/]+\.conf$")
        arc = zfs_arc_max(options or [])
        # Determine if the plain modprobe.d writes don't leave an ARC cap OpenZFS honours
        if options is None or not arc_ok(arc):
            failures.append("zfs: ZFS is installed, but no cat > /etc/modprobe.d/*.conf <<'EOF' sets "
                            "'options zfs zfs_arc_max=<bytes>' (at least 64 MiB) as the last value read (got "
                            "%r; the ARC takes half of the RAM by default)" % arc)
        modules = heredoc_lines(scripts, r"^/etc/modules-load\.d/[^/]+\.conf$")
        # Determine if no plain modules-load.d write loads zfs at boot
        if not modules or "zfs" not in modules:
            failures.append("zfs: ZFS is installed, but no cat > /etc/modules-load.d/*.conf <<'EOF' "
                            "lists zfs, so the module loads too late for zfs-import-cache and zfs-mount")
    # The kernel command line overrides modprobe.d; iterate over the bootloader line and the script words
    texts = [getattr(handler.bootloader, "appendLine", "") or ""]
    texts += [w for _s, commands, _e in scripts for c in commands or [] for w in c.words]
    for value in [m for text in texts for m in re.findall(r"\bzfs\.zfs_arc_max=(\S*)", text)]:
        # Determine if the kernel command line sets an ARC cap OpenZFS doesn't honour
        if not arc_ok(value):
            failures.append("zfs: the kernel command line sets zfs.zfs_arc_max=%s, which overrides "
                            "modprobe.d and isn't a cap of at least 64 MiB" % value)


def check_lab_network(handler, lines, pins, failures):
    """The lab VM's static network is the human's literal values, everywhere it appears."""
    # Iterate over the header fields and the pinned values they must start with
    for field, key in (("IP", "ip"), ("GATEWAY", "gateway"), ("SUBNET MASK", "netmask"),
                       ("NAMESERVER", "nameserver"), ("Hostname", "hostname")):
        value = (header_field(lines, field) or "").split(" ")[0]
        # Determine if the header field differs from the pin
        if value != pins[key]:
            failures.append("lab: the header's %s is %r, expected '%s'" % (field, value, pins[key]))
    networks = handler.network.network
    # Determine if there isn't exactly one network line
    if len(networks) != 1:
        failures.append("lab: %d network lines, expected 1" % len(networks))
    expected = {"bootproto": "static", "ip": pins["ip"], "netmask": pins["netmask"],
                "gateway": pins["gateway"], "nameserver": pins["nameserver"],
                "hostname": pins["hostname"]}
    # Iterate over the network lines; each must be the pinned static network
    for network in networks:
        actual = {"bootproto": network.bootProto, "ip": network.ip, "netmask": network.netmask,
                  "gateway": network.gateway, "nameserver": network.nameserver,
                  "hostname": network.hostname}
        # Iterate over the options; report each that differs
        for key, value in expected.items():
            if actual[key] != value:
                failures.append("lab: network --%s is %r, expected '%s'" % (key, actual[key], value))
    ip_option = "%s::%s:%s:::none" % (pins["ip"], pins["gateway"], pins["netmask"])
    boot = [line for line in header_lines(lines) if "inst.ks=" in line]
    # Iterate over the GRUB lines, if the header gives any; each needs the pinned ip= and nameserver=
    for line in boot:
        ips = re.findall(r"\bip=(\S+)", line)
        servers = re.findall(r"\bnameserver=(\S+)", line)
        # Determine if the GRUB line's network differs
        if ips != [ip_option] or servers != [pins["nameserver"]]:
            failures.append("lab: a header GRUB line has ip=%s nameserver=%s, expected ip=%s "
                            "nameserver=%s" % (",".join(ips) or "(none)", ",".join(servers) or "(none)",
                                               ip_option, pins["nameserver"]))


def check_lab_disk(handler, disk, failures):
    """The lab VM installs on this disk only (the one its guard chose), leaving the data disks alone."""
    # Determine if ignoredisk doesn't limit the install to the disk
    if handler.ignoredisk.onlyuse != [disk]:
        failures.append("lab: ignoredisk --only-use is %r, expected '%s'"
                        % (",".join(handler.ignoredisk.onlyuse), disk))
    # Determine if clearpart clears more or other disks
    if handler.clearpart.drives != [disk]:
        failures.append("lab: clearpart --drives is %r, expected '%s'"
                        % (",".join(handler.clearpart.drives), disk))
    # Determine if the layout has no partitions
    if not handler.partition.partitions:
        failures.append("lab: no part lines in %s" % DISK_FILE)
    # Iterate over the partitions; each must be on the disk
    for part in handler.partition.partitions:
        if part.disk != disk:
            failures.append("lab: part %s has --ondisk=%r, expected '%s'" % (part.mountpoint, part.disk, disk))
    # Determine if the boot loader goes on another disk
    if handler.bootloader.bootDrive not in ("", None, disk):
        failures.append("lab: bootloader --boot-drive is %r, expected '%s'"
                        % (handler.bootloader.bootDrive, disk))


def substitutions(text):
    """Return the text inside each "$(...)" and backquoted command in a word (not "$((...))")."""
    found = []
    index = 0
    # Iterate over the characters; collect each substitution's inner text
    while index < len(text):
        # Determine what starts here
        if text.startswith("$((", index):
            index += 3
        elif text.startswith("$(", index):
            # Try to find the end of the substitution
            try:
                end = match_close(text, index + 1)
            except ShellError:
                end = len(text) + 1
            found.append(text[index + 2:end - 1])
            index = end
        elif text[index] == "`":
            end = text.find("`", index + 1)
            end = len(text) if end < 0 else end
            found.append(text[index + 1:end])
            index = end + 1
        else:
            index += 1
    return found


def guard_command_problems(guard):
    """Return the guard's commands that name a path or are worked out at run time, which the test's PATH can't contain.

    Reads every simple command, and every command inside a "$(...)" or
    backquotes; skips assignments and the command, exec and builtin
    prefixes to find the command name (the same rule as the preseed library's).
    """
    problems = []
    pending = [guard]
    # Iterate over the guard and the substitutions found in it
    while pending:
        text = pending.pop(0)
        # Try to read the text
        try:
            commands = split(lex(text))
        except ShellError as error:
            problems.append("has %s, which the checks can't analyse" % error)
            continue
        # Iterate over the commands
        for command in commands:
            # Iterate over the words and redirection targets; queue their substitutions
            for word in command.words + [target for _op, target, _heredoc in command.redirs]:
                pending.extend(substitutions(word))
            words = command.words
            index = 0
            # Iterate over the assignments; skip them
            while index < len(words) and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", words[index]):
                index += 1
            # Iterate over the prefixes and their options
            while index < len(words) and words[index] in ("command", "exec", "builtin"):
                index += 1
                while index < len(words) and words[index].startswith("-") and words[index] != "-v":
                    index += 1
                # Determine if it's "command -v", which only looks a name up
                if index < len(words) and words[index] == "-v":
                    index = len(words)
            # Determine if no command name is left
            if index >= len(words):
                continue
            word = words[index]
            # Determine if the name is a path or is worked out at run time
            if "/" in word:
                problems.append("runs '%s' by its path" % word)
            elif "$" in word or "`" in word:
                problems.append("runs '%s', a command name worked out at run time" % word)
    return problems


@functools.lru_cache(maxsize=None)
def sandbox_prefix():
    """Return the command words that run the guard in new network, IPC and UTS namespaces, or [] if they're unavailable.

    As root: unshare, then setpriv to the user nobody. Otherwise: unshare
    with a new user namespace. Each form is tried once first, so a machine
    without them falls back to the plain run.
    """
    unshare = shutil.which("unshare", path="/usr/bin:/bin:/usr/sbin:/sbin")
    setpriv = shutil.which("setpriv", path="/usr/bin:/bin:/usr/sbin:/sbin")
    # Determine if unshare is missing
    if not unshare:
        return ()
    # Determine if the checks run as root
    if os.geteuid() == 0:
        # Determine if setpriv is missing; the plain run drops to nobody itself
        if not setpriv:
            return ()
        import pwd  # pylint: disable=import-outside-toplevel
        nobody = pwd.getpwnam("nobody")
        prefix = (unshare, "--net", "--ipc", "--uts", "--", setpriv, "--reuid=%d" % nobody.pw_uid,
                  "--regid=%d" % nobody.pw_gid, "--clear-groups", "--no-new-privs")
    else:
        prefix = (unshare, "--user", "--net", "--ipc", "--uts", "--")
    # Try the prefix once
    try:
        works = subprocess.run(list(prefix) + ["/bin/sh", "-c", "exit 0"], stdin=subprocess.DEVNULL,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                               timeout=GUARD_TIMEOUT, check=False).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        works = False
    return prefix if works else ()


def sandboxed(text, shell, work, environment, errors):
    """Run a script's text in the sandbox (see run_guard); return its exit code, or None if it timed out.

    work is a temporary folder the caller has filled; its "state" folder is
    given to the user nobody when the checks run as root. The script's
    output is thrown away, and its errors go to the file errors (which may
    be /dev/full, where every write fails).
    """
    state = os.path.join(work, "state")
    options = {}
    prefix = list(sandbox_prefix())
    # Determine if the checks run as root; drop to nobody (setpriv does it when the prefix is used)
    if os.geteuid() == 0:
        import pwd  # pylint: disable=import-outside-toplevel
        nobody = pwd.getpwnam("nobody")
        os.chmod(work, 0o755)
        # Iterate over the state folder and everything in it; give each to nobody
        for folder, _folders, files in os.walk(state):
            for path in [folder] + [os.path.join(folder, name) for name in files]:
                os.chown(path, nobody.pw_uid, nobody.pw_gid)
        if not prefix:
            options = {"user": nobody.pw_uid, "group": nobody.pw_gid, "extra_groups": []}
    with open(errors, "w", encoding="utf-8") as handle:
        process = subprocess.Popen(prefix + [shell, "-c", text], env=environment, cwd=state,
                                   stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=handle,
                                   start_new_session=True, **options)
    # Try to wait for the script
    try:
        code = process.wait(timeout=GUARD_TIMEOUT)
    except subprocess.TimeoutExpired:
        code = None
    # Try to kill anything the script left running in its session
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except (ProcessLookupError, PermissionError):
        pass
    process.wait()
    return code


def write_stub(path, text):
    """Write an executable script."""
    with open(path, "w", encoding="ascii") as handle:
        handle.write(text)
    os.chmod(path, 0o755)


def link_tools(tools, bin_dir):
    """Link each tool this machine has into the sandbox's only PATH folder."""
    # Iterate over the tools; link each one that exists
    for tool in tools:
        found = shutil.which(tool, path="/usr/bin:/bin")
        if found:
            os.symlink(found, os.path.join(bin_dir, tool))


def write_wait_stubs(bin_dir, state, sleep_fails):
    """Write the sleep stub (and, if sleep_fails, a tail stub) that show whether the guard waits.

    Normally, sleep succeeds at once WAIT_ROUNDS times, so a wait that ends
    after one or a few good sleeps is seen to end; the next sleep makes the file
    "waited" and kills the guard, which would otherwise wait for good. If
    sleep_fails, it fails at once instead, as if it had been stopped, and so does
    the first "tail -f"; only the second one makes "waited" and kills the guard.
    A guard that then calls sleep 20 times spins, and is killed with no "waited".
    """
    held = ": > '%s/waited'; kill -KILL \"$PPID\"" % state
    # Determine if sleep should fail
    if sleep_fails:
        write_stub(os.path.join(bin_dir, "sleep"), "#!/bin/sh\necho >> '%s/sleeps'\ntest \"$(wc -l < '%s/sleeps')\" -lt 20 || "
                   "kill -KILL \"$PPID\"\nexit 1\n" % (state, state))
        write_stub(os.path.join(bin_dir, "tail"), "#!/bin/sh\ntest \"$1\" = -f || exit 1\necho >> '%s/tails'\n"
                   "test \"$(wc -l < '%s/tails')\" -lt 2 || { %s; }\nexit 1\n" % (state, state, held))
    else:
        write_stub(os.path.join(bin_dir, "sleep"), "#!/bin/sh\necho >> '%s/sleeps'\ntest \"$(wc -l < '%s/sleeps')\" -le %d || "
                   "{ %s; }\nexit 0\n" % (state, state, WAIT_ROUNDS, held))


def run_guard(guard, machine, sleep_fails=False, udevadm=0, stderr_fails=None, disk_file_fails=False):
    """Run the guard on a fake machine; return (exit code, or None if it timed out; whether it waited for good; what it showed on console 9; commands not found; its DISK_FILE, or None; what it wrote to standard error).

    machine is a dictionary: disks (each one's SCSI address, name and size
    in sectors), vendor and product (the SMBIOS strings; None for none),
    cmdline (the boot line) and keys (the ISO's key file; None for none).
    The guard's literal /sys/, /proc/cmdline, /dev/tty9, DISK_FILE and KEY_FILE
    paths are rewritten to fakes in a temporary folder.

    The guard runs under /bin/sh with an empty environment except a PATH of
    stubs (sleep, logger and ssh-keygen) and links to GUARD_TOOLS, in a new
    session that is killed after GUARD_TIMEOUT seconds; as the user nobody
    when the checks run as root; and, where unshare works, in new network,
    IPC and UTS namespaces. Commands the shell reports as not found are
    returned even if the guard hides their exit 127. The sleep stub, or with
    sleep_fails the tail stub, kills a guard that waits (see write_wait_stubs).
    udevadm is the exit code of the udevadm stub, or None for no udevadm.
    stderr_fails is "full" for a standard error on /dev/full, "closed" for
    one that is closed, or None for neither; then nothing it writes there is
    kept, and no command not found is seen. With disk_file_fails, the fake
    DISK_FILE is a folder, so writing it fails.
    """
    with tempfile.TemporaryDirectory() as work:
        fakes = {"sys/class/dmi/id/sys_vendor": machine["vendor"],
                 "sys/class/dmi/id/product_name": machine["product"],
                 "cmdline": machine["cmdline"]}
        # Iterate over the disks; each has a size under /sys/block and under its SCSI address, as on a real machine
        for address, name, sectors in machine["disks"]:
            fakes["sys/block/%s/size" % name] = sectors
            fakes["sys/bus/scsi/devices/%s/block/%s/size" % (address, name)] = sectors
        # Iterate over the other entries a real machine has there
        for name in ("host0", "target0:0:0"):
            fakes["sys/bus/scsi/devices/%s/uevent" % name] = ""
        # Iterate over the fake files; write each one that should exist
        for path, value in fakes.items():
            # Determine if the file should exist
            if value is not None:
                path = os.path.join(work, path)
                os.makedirs(os.path.dirname(path), exist_ok=True)
                with open(path, "w", encoding="ascii") as handle:
                    handle.write("%s\n" % value)
        keys = os.path.join(work, "keys")
        # Determine if the ISO holds a key file
        if machine["keys"] is not None:
            with open(keys, "w", encoding="ascii") as handle:
                handle.write(machine["keys"])
        bin_dir = os.path.join(work, "bin")
        state = os.path.join(work, "state")
        os.makedirs(bin_dir)
        os.makedirs(state)
        console = os.path.join(state, "tty9")
        disk_file = os.path.join(state, "disk.cfg")
        # Determine if writing DISK_FILE should fail; a folder in its place can't be written
        if disk_file_fails:
            os.makedirs(disk_file)
        write_wait_stubs(bin_dir, state, sleep_fails)
        # Stub logger: the installer's logger isn't needed here
        write_stub(os.path.join(bin_dir, "logger"), "#!/bin/sh\nexit 0\n")
        # Determine if there's a udevadm; stub it, as there are no devices to wait for
        if udevadm is not None:
            write_stub(os.path.join(bin_dir, "udevadm"), "#!/bin/sh\nexit %d\n" % udevadm)
        write_stub(os.path.join(bin_dir, "ssh-keygen"), KEYGEN_STUB)
        link_tools([tool for tool in GUARD_TOOLS if not os.path.exists(os.path.join(bin_dir, tool))], bin_dir)
        command = guard
        # Iterate over the paths the guard uses; point each at its fake
        for path, fake in ((r"/sys(?=/)", os.path.join(work, "sys")), (r"/proc/cmdline\b", os.path.join(work, "cmdline")),
                           (r"/dev/tty9\b", console), (re.escape(DISK_FILE) + r"\b", disk_file), (re.escape(KEY_FILE) + r"\b", keys)):
            command = re.sub(r"(?<![\w./-])" + path, lambda _match, fake=fake: fake, command)
        environment = {"PATH": bin_dir, "HOME": state, "LC_ALL": "C"}
        errors = "/dev/full" if stderr_fails == "full" else os.path.join(work, "stderr")
        # Determine if standard error should be closed; the guard closes it first
        if stderr_fails == "closed":
            command = "exec 2>&-\n" + command
        code = sandboxed(command, "/bin/sh", work, environment, errors)
        logged = ""
        # Determine if standard error went to a file; /dev/full reads as endless NULs
        if stderr_fails != "full":
            with open(errors, encoding="utf-8", errors="replace") as handle:
                logged = handle.read()
        # bash says "/bin/sh: line 1: <name>: command not found"; dash "/bin/sh: 1: <name>: not found"
        missing = sorted(set(re.findall(r"^\S*sh: (?:line \d+: |\d+: )?(.+?): (?:command )?not found$",
                                        logged, re.MULTILINE)))
        shown = ""
        # Determine if the guard wrote to console 9
        if os.path.exists(console):
            with open(console, encoding="utf-8", errors="replace") as handle:
                shown = handle.read()
        chosen = None
        # Determine if the guard wrote the lines that name the OS disk
        if os.path.isfile(disk_file):
            with open(disk_file, encoding="utf-8", errors="replace") as handle:
                chosen = handle.read()
        return code, code == -signal.SIGKILL and os.path.exists(os.path.join(state, "waited")), shown, missing, chosen, logged


def layout_mib(handler):
    """Return the MiB the partitions and logical volumes need, counting --grow parts at their --size."""
    parts = sum(part.size or 0 for part in handler.partition.partitions)
    volumes = sum(volume.size or 0 for volume in handler.logvol.lvList)
    return parts + volumes


def machine_disks(disks, minimum):
    """Return a DISK_CASES entry's disks with their sizes in sectors (0 and -1 are the minimum and one less)."""
    return [(address, name, minimum + size if size in (0, -1) else size) for address, name, size in disks]


def ends_settle_early(word):
    """Return True for a udevadm settle option that can end the wait before the disks are set up: -E, or --exit-if-exists or an abbreviation of it."""
    name = word.split("=", 1)[0]
    return word.startswith("-E") or (len(name) > 2 and "--exit-if-exists".startswith(name))


def is_settle(command):
    """Return True for a command that runs "udevadm settle --timeout=N", N > 0, and that the guard always waits for.

    The command must be at the top level (in no if, loop or { }), in the foreground (not sent to the
    background with &), with no && or || before it that could skip it, and without -E or
    --exit-if-exists, which can end the wait early.
    """
    words = command.words
    timeouts = [w[len("--timeout="):] for w in words[2:] if w.startswith("--timeout=")]
    return (words[:2] == ["udevadm", "settle"] and command.depth == 0 and command.before in PLAIN
            and command.after != "&" and not any(ends_settle_early(w) for w in words[2:])
            and len(timeouts) == 1 and timeouts[0].isdigit() and int(timeouts[0]) > 0)


def check_lab_guard(version, path, lines, scripts, pins, failures):
    """A %pre guard stops the install, with a message, on the wrong machine, disk or ISO, and lets the right ones through (lab VM)."""
    early = [describe(s[0]) for s in scripts if s[0].type in (KS_SCRIPT_PRE, KS_SCRIPT_PREINSTALL)]
    # Determine if a script besides the guard runs before the disks are partitioned
    if len(early) > 1:
        failures.append("lab: %d scripts run before the disks are partitioned (%s), expected only the guard, a %%pre; "
                        "another could change a disk before the guard, or after it" % (len(early), ", ".join(early)))
    disk = pins["disk"]
    field = header_field(lines, "OS disk") or ""
    storage = header_field(lines, "Storage") or ""
    # Determine if the header's Storage names another disk
    if not storage.startswith(disk + " "):
        failures.append("lab: the header's Storage is %r, expected '%s ...'" % (storage, disk))
    match = re.match("^" + re.escape(disk) + r",\s+at least\s+(\d+)\s+GiB\b", field)
    # Determine if the header doesn't give the disk and its minimum size
    if not match:
        failures.append("lab: the header's OS disk is %r, expected '%s, at least N GiB'" % (field, disk))
        return
    gib = int(match.group(1))
    handler = parse(version, path)
    # Determine if the kickstart names a disk itself; its name differs from one start to the next
    if (handler.ignoredisk.onlyuse or handler.ignoredisk.ignoredisk or handler.clearpart.drives or handler.clearpart.type is not None
            or handler.bootloader.bootDrive or handler.partition.partitions or handler.autopart.autopart):
        failures.append("lab: the ignoredisk, clearpart and part lines (and any --boot-drive) must come only from %s, which the guard "
                        "writes, because a disk's name differs from one start to the next" % DISK_FILE)
    guards = [s for s in scripts if s[0].type == KS_SCRIPT_PRE
              and "/sys/bus/scsi/devices/" in script_text(s[0]) and DISK_FILE in script_text(s[0])]
    # Determine if no %pre finds the disk by its SCSI address
    if not guards:
        failures.append("lab: no %%pre finds the OS disk in /sys/bus/scsi/devices/ and writes %s, so nothing stops the "
                        "install on the wrong disk" % DISK_FILE)
        return
    includes = sum(line.split() == ["%include", DISK_FILE] for line in lines)
    # Determine if the kickstart doesn't include the file exactly once
    if includes != 1:
        failures.append("lab: %d '%%include %s' lines, expected 1" % (includes, DISK_FILE))
    script = guards[0][0]
    # Determine if a failed guard wouldn't stop the install
    if not script.errorOnFail:
        failures.append("lab: the disk guard %s has no --erroronfail, so the install would carry on" % describe(script))
    # Determine if the guard isn't run by sh
    if shell_of(script.interp) != "sh":
        failures.append("lab: the disk guard %s must run under sh (no --interpreter, or /bin/sh), the "
                        "shell the checks run it with" % describe(script))
        return
    guard = script_text(script)
    commands = guards[0][1] or []
    listing = [n for n, c in enumerate(commands) if c.mentions(r"/sys/bus/scsi/devices/")]
    settles = [n for n, c in enumerate(commands) if is_settle(c)]
    # Determine if the guard lists the disks before udev has set up those found so far (PaulBlart's L1)
    if not settles or not listing or settles[0] > listing[0]:
        failures.append("lab: the disk guard must run 'udevadm settle' before it lists the disks: at the top level, in "
                        "the foreground, with a --timeout= above 0, without -E or --exit-if-exists, and with no && or "
                        "|| before it; otherwise a second disk at LUN 0 detected late could be chosen instead of refused")
    problems = guard_command_problems(guard)
    # Determine if the guard runs commands by path, or ones worked out at run time
    if problems:
        for problem in problems:
            failures.append("lab: the disk guard %s %s; it may use only sleep, logger, ssh-keygen, the "
                            "shell's built-ins and %s, by name" % (describe(script), problem, ", ".join(GUARD_TOOLS)))
        return
    minimum = gib * 1024 * 1024 * 2
    good = {"disks": machine_disks((("0:0:0:0", "sda", 0),), minimum), "vendor": HYPERV[0], "product": HYPERV[1],
            "cmdline": "BOOT_IMAGE=/images/pxeboot/vmlinuz quiet", "keys": None}
    keyed = "BOOT_IMAGE=/images/pxeboot/vmlinuz ozo.rootkey=1 quiet"
    # The reason line each refusal must show, by kind
    reasons = {"computer": "This computer isn't a Hyper-V virtual machine.",
               "disk": "The first disk (%s) is missing or smaller than %d GiB." % (disk, gib),
               "many": "More than one disk is a first disk (%s)." % disk,
               "missing": "This ISO should hold an SSH public key, but it's missing.",
               "damaged": "This ISO's SSH public key is damaged."}
    # Iterate over the cases: (description, what differs from a good machine, the kind of refusal, or None if it should pass)
    for description, changes, kind in (
            *((text, {"disks": machine_disks(disks, minimum)}, refusal) for text, disks, refusal, _disk in DISK_CASES),
            ("a QEMU computer", {"vendor": "QEMU", "product": "Standard PC (Q35 + ICH9, 2009)"}, "computer"),
            ("a QEMU computer with ozo.guard=any-vm on the boot line",
             {"vendor": "QEMU", "product": "Standard PC (Q35 + ICH9, 2009)", "cmdline": "ozo.guard=any-vm"}, "computer"),
            ("a Microsoft computer that isn't a virtual machine", {"product": "Surface Pro 9"}, "computer"),
            ("a product name that only starts with 'Virtual Machine'", {"product": "Virtual Machine 2"}, "computer"),
            ("another vendor's 'Virtual Machine'", {"vendor": "Example Corporation"}, "computer"),
            ("a vendor name that only starts with 'Microsoft Corporation'", {"vendor": "Microsoft Corporation Ltd"}, "computer"),
            ("a product name that only ends with 'Virtual Machine'", {"product": "Example Virtual Machine"}, "computer"),
            ("a computer with no SMBIOS strings", {"vendor": None, "product": None}, "computer"),
            ("ozo.rootkey=1 and no key file", {"cmdline": keyed}, "missing"),
            ("ozo.rootkey=1 and an empty key file", {"cmdline": keyed, "keys": ""}, "missing"),
            ("ozo.rootkey=1 and a damaged key", {"cmdline": keyed, "keys": BAD_KEY}, "damaged"),
            ("ozo.rootkey=1, a good key and a damaged one", {"cmdline": keyed, "keys": GOOD_KEY + BAD_KEY}, "damaged"),
            ("a damaged key without ozo.rootkey=1", {"keys": BAD_KEY}, "damaged"),
            ("ozo.rootkey=1 and a damaged key with no newline", {"cmdline": keyed, "keys": JUNK}, "damaged"),
            ("a damaged key with no newline, without ozo.rootkey=1", {"keys": JUNK}, "damaged"),
            ("ozo.rootkey=1, a good key and a damaged one with no newline", {"cmdline": keyed, "keys": GOOD_KEY + JUNK}, "damaged"),
            ("ozo.rootkey=1 and a file with only a blank line", {"cmdline": keyed, "keys": "\n"}, "damaged"),
            ("ozo.rootkey=1 and a good key with no newline", {"cmdline": keyed, "keys": GOOD_KEY.rstrip("\n")}, None),
            ("an empty key file without ozo.rootkey=1", {"keys": ""}, None),
            ("ozo.rootkey=1 and two good keys", {"cmdline": keyed, "keys": GOOD_KEY + OTHER_KEY}, None),
            ("a good key without ozo.rootkey=1", {"keys": GOOD_KEY}, None),
            ("ozo.rootkey=10 and no key file", {"cmdline": "ozo.rootkey=10"}, None)):
        should_stop = kind is not None
        machine = dict(good)
        machine.update(changes)
        code, waited, shown, missing, chosen, logged = run_guard(guard, machine)
        # Determine if the shell reported a command it couldn't find, whatever the exit code
        if missing and code != 127:
            failures.append("lab: the disk guard uses a command the test doesn't provide ('%s') for %s, and "
                            "hides its exit 127" % ("', '".join(missing), description))
        # Determine what the guard did
        if code is None:
            failures.append("lab: the disk guard didn't finish within %d s for %s; it must wait with sleep (which "
                            "the test replaces), not a busy loop or another blocking command" % (GUARD_TIMEOUT, description))
            # Every other case would wait as long
            return
        elif code == 127:
            failures.append("lab: the disk guard uses a command the test doesn't provide (exit 127) for %s; "
                            "it may use only sleep, logger, ssh-keygen, the shell's built-ins and %s"
                            % (description, ", ".join(GUARD_TOOLS)))
        elif should_stop and code == 0:
            failures.append("lab: the disk guard doesn't stop for %s (exit 0)" % description)
        elif should_stop and not waited:
            failures.append("lab: the disk guard stops for %s but doesn't wait, so Anaconda's traceback hides its "
                            "message" % description)
        elif not should_stop and (code != 0 or waited):
            failures.append("lab: the disk guard stops for %s (exit %d)" % (description, code))
        # Determine if it stopped without a plain message: what to do, and the escape sequence that brings console 9 to the front
        if should_stop and code:
            for text in ("Nothing was written", "Turn this computer off", "\x1b[12;9]"):
                if text not in shown:
                    failures.append("lab: the disk guard doesn't show %r on console 9 for %s" % (text, description))
            given = [name for name, reason in reasons.items() if reason in shown]
            # Determine if it gives the wrong reason, none, or more than one
            if given != [kind]:
                failures.append("lab: the disk guard must show the reason %r for %s, but shows %s"
                                % (reasons[kind], description, " and ".join(repr(reasons[name]) for name in given) or "no known reason"))
            # Determine if it offers to try again for anything but the disk, or not for the disk
            if ("or try again" in shown) != (kind == "disk"):
                failures.append("lab: the disk guard must say 'or try again' for a wrong disk and nothing else, "
                                "but gets it wrong for %s" % description)
        # Determine if it named a disk on a machine it refuses
        if should_stop and chosen is not None:
            failures.append("lab: the disk guard writes %s for %s, which it must refuse" % (DISK_FILE, description))
        # Determine if it logged a chosen disk on a machine it refuses
        if should_stop and CHOSEN_LOG in logged:
            failures.append("lab: the disk guard logs '%s ...' for %s, which it must refuse" % (CHOSEN_LOG, description))
        # Determine if it should have chosen a disk
        if not should_stop and code == 0:
            expected = dict((text, name) for text, _disks, _refusal, name in DISK_CASES).get(description, "sda")
            # Determine if it didn't log the disk it chose, so the install's logs wouldn't name it
            if "%s /dev/%s," % (CHOSEN_LOG, expected) not in logged:
                failures.append("lab: the disk guard doesn't log '%s /dev/%s, ...' on standard error for %s, so the "
                                "install's logs wouldn't name the disk it chose" % (CHOSEN_LOG, expected, description))
            found = []
            check_lab_disk(parse(version, path, chosen or ""), expected, found)
            failures.extend("%s (for %s)" % (failure, description) for failure in found)
            needed = layout_mib(parse(version, path, chosen or ""))
            # Determine if the minimum is smaller than the layout
            if gib * 1024 < needed and description == "a first disk of the minimum size":
                failures.append("lab: the header's OS disk minimum is %d GiB (%d MiB), but the layout needs %d MiB"
                                % (gib, gib * 1024, needed))
        # Determine if it showed something without stopping
        if not should_stop and shown:
            failures.append("lab: the disk guard shows a message for %s, which it lets through" % description)
    # Iterate over a udevadm that fails and none at all (D24): the guard must behave as before
    for description, udevadm in (("a udevadm that fails", 1), ("no udevadm", None)):
        code, waited, shown, missing, chosen, _logged = run_guard(guard, good, udevadm=udevadm)
        found = []
        # Determine if the guard didn't let a good machine through quietly, or used another missing command
        if code != 0 or waited or shown or [name for name in missing if name != "udevadm"]:
            failures.append("lab: the disk guard must ignore %s and let a good machine through quietly, but exits %s%s"
                            % (description, code, " and shows a message" if shown else ""))
        else:
            check_lab_disk(parse(version, path, chosen or ""), "sda", found)
        failures.extend("%s (for %s)" % (failure, description) for failure in found)
    # Iterate over a standard error that fails, full or closed: the log line must never stop an install
    for description, stderr_fails in (("a full standard error", "full"), ("a closed standard error", "closed")):
        code, waited, shown, _missing, chosen, _logged = run_guard(guard, good, stderr_fails=stderr_fails)
        found = []
        # Determine if the guard didn't let a good machine through quietly, so its log line could stop an install
        if code != 0 or waited or shown:
            failures.append("lab: the disk guard must let a good machine through quietly with %s, where its log line can't be "
                            "written, but exits %s%s; end the line with '|| :'" % (description, code, " and shows a message" if shown else ""))
        else:
            check_lab_disk(parse(version, path, chosen or ""), "sda", found)
        failures.extend("%s (for %s)" % (failure, description) for failure in found)
    # Run the guard on a good machine where DISK_FILE can't be written: the install must stop, with no disk logged
    code, waited, shown, _missing, _chosen, logged = run_guard(guard, good, disk_file_fails=True)
    # Determine if the guard carried on without the file
    if code == 0 and not waited:
        failures.append("lab: the disk guard exits 0 when it can't write %s, so the install would carry on without it" % DISK_FILE)
    # Determine if the guard logged a disk it couldn't name for Anaconda
    if CHOSEN_LOG in logged:
        failures.append("lab: the disk guard logs '%s ...' although it couldn't write %s; log it only after the file" % (CHOSEN_LOG, DISK_FILE))
    # Run the guard once more, on a machine it refuses, with a sleep that fails
    code, waited = run_guard(guard, dict(good, disks=[]), sleep_fails=True)[:2]

    # Determine if the guard stopped waiting, or went round its loop without stopping
    if not waited:
        failures.append("lab: the disk guard doesn't keep waiting, quietly, when sleep fails (exit %s); use "
                        "'while :; do sleep 3600 || tail -f /dev/null; done'" % code)
    # Run the guard again with a wait that ends at once; it must still fail, so the install stops
    ended, loops = re.subn(r"\bwhile (?::|true);", "while false;", guard)
    code = run_guard(ended, dict(good, disks=[]))[0] if loops else 0
    # Determine if the guard has no such loop, or lets the install carry on
    if not code:
        failures.append("lab: the disk guard must end with 'exit 1' after its 'while :;' loop, so that the install stops "
                        "even if the wait ends")


def shadow_state(sysroot):
    """Return (locked, expired) for root in a fake installed system's shadow file; expired if it can't tell.

    Locked: the password field holds only "!" or "*", no hash; a hash kept
    behind a "!" (usermod -L) counts as not locked, because an unlock brings
    the published password back. Expired, as pam_unix sees it with no
    maximum age: the last change is day 0. An empty last change is not
    expired. A date is turned into its day; the date stub's clock reads
    1970-01-01, as an installer's unset clock would. Anything unreadable
    counts as expired and unlocked, the published password in use.
    """
    try:
        with open(os.path.join(sysroot, "etc", "shadow"), encoding="ascii") as handle:
            fields = [line.split(":") for line in handle.read().splitlines() if line.startswith("root:")][0]
        locked = re.match(r"^[!*]+$", fields[1]) is not None
        changed = fields[2]
        # Determine if the last change is empty, which never expires
        if changed == "":
            return locked, False
        # Determine if the last change is a date, as "chage -d YYYY-MM-DD" takes it, or a day number
        if re.match(r"^\d{4}-\d{2}-\d{2}$", changed):
            changed = (datetime.date.fromisoformat(changed) - datetime.date(1970, 1, 1)).days
        return locked, int(changed) == 0
    except (OSError, IndexError, ValueError):
        return False, True


def password_words(state):
    """Return a (locked, expired) state in words, for messages."""
    return "%s and %s" % ("locked" if state[0] else "not locked", "expired" if state[1] else "not expired")


def run_key_section(text, keys, existing, fail=None):
    """Run the key section on a fake installed system; return (exit code, authorized_keys or None, its mode, the folder's mode, its output, (locked, expired)).

    keys is the ISO's key file and existing is root's authorized_keys
    before the section runs; None for none, or FOLDER to make it a folder,
    which can't be written. fail names a command that fails in the
    installed system (usermod or chage), or is APPEND for a cat that
    appends only the first line of the ISO's key file and exits 0 (so only
    the check that authorized_keys ends with the keys can stop the
    section). Root's password starts expired, as %post leaves it. The output is what Anaconda would put in the section's
    log. Sandboxed as in run_guard.
    """
    with tempfile.TemporaryDirectory() as work:
        bin_dir = os.path.join(work, "bin")
        sysroot = os.path.join(work, "state", "sysroot")
        root = os.path.join(sysroot, "root")
        folder = os.path.join(root, ".ssh")
        path = os.path.join(folder, "authorized_keys")
        os.makedirs(bin_dir)
        os.makedirs(root)
        os.makedirs(os.path.join(sysroot, "etc"))
        with open(os.path.join(sysroot, "etc", "shadow"), "w", encoding="ascii") as handle:
            handle.write(SHADOW_ROOT)
        # Determine if a command in the installed system should fail
        if fail:
            open(os.path.join(work, "state", "fail-" + fail), "w", encoding="ascii").close()
        # Determine if root's authorized_keys should be a folder, which can't be written
        if existing is FOLDER:
            os.makedirs(path)
        # ElseIf determine if root already has an authorized_keys
        elif existing is not None:
            os.makedirs(folder, 0o755)
            with open(path, "w", encoding="ascii") as handle:
                handle.write(existing)
        key_file = os.path.join(work, "keys")
        # Determine if the ISO holds a key file
        if keys is not None:
            with open(key_file, "w", encoding="ascii") as handle:
                handle.write(keys)
        write_stub(os.path.join(bin_dir, "ssh-keygen"), KEYGEN_STUB)
        write_stub(os.path.join(bin_dir, "chroot"), CHROOT_STUB.format(root=sysroot))
        write_stub(os.path.join(bin_dir, "date"), DATE_STUB)
        # Determine if appending the keys should store only their first line
        if fail == APPEND:
            write_stub(os.path.join(bin_dir, "cat"), APPEND_STUB.format(keys=key_file, cat=shutil.which("cat", path="/usr/bin:/bin")))
        link_tools([tool for tool in GUARD_TOOLS + ("chmod", "install", "mkdir", "mv")
                    if not os.path.exists(os.path.join(bin_dir, tool))], bin_dir)
        command = text.replace("/mnt/sysroot", sysroot).replace(KEY_FILE, key_file)
        output = os.path.join(work, "state", "output")
        code = sandboxed("exec > '%s'\n%s" % (output, command), "/bin/bash", work, {"PATH": bin_dir, "LC_ALL": "C"},
                         os.path.join(work, "stderr"))
        with open(output, encoding="utf-8", errors="replace") as handle:
            logged = handle.read()
        password = shadow_state(sysroot)
        # Determine if there's no authorized_keys file
        if not os.path.isfile(path):
            return code, None, None, None, logged, password
        with open(path, encoding="ascii", errors="replace") as handle:
            return code, handle.read(), os.stat(path).st_mode & 0o777, os.stat(folder).st_mode & 0o777, logged, password


def logs_keys(logged, keys):
    """Return whether a log holds the fingerprint (as the ssh-keygen stub prints it) of each of the keys and nothing else's, or "none" if there are no keys."""
    wanted = ["SHA256:" + line.split()[1] for line in (keys or "").splitlines()]
    return re.findall(r"SHA256:\S+", logged) == wanted and ("none" in logged) == (not wanted)


def check_lab_order(posts, failures):
    """The first %post expires root's password straight after "set -e", then sets up SSH before anything that could fail (lab VM)."""
    # Iterate over the %post sections; find the one that expires root's password
    for position, (script, commands, _error) in enumerate(posts):
        expiry = [n for n, c in enumerate(commands or []) if is_expiry(effective(c.words), "root")]
        # Determine if the section doesn't expire it
        if not expiry:
            continue
        before = [c for c in commands[:expiry[0]] if not errexit_change(effective(c.words))]
        # Determine if anything else runs first, in this section or an earlier one
        if before or position:
            first = "'%s'" % before[0].text() if before else describe(posts[0][0])
            failures.append("policy: 'chage -d 0 root' must come straight after 'set -e' in the first %%post, before %s, "
                            "whose failure would leave the published password unexpired" % first)
        drop_in = [n for n, c in enumerate(commands) if c.mentions(r"/etc/ssh/sshd_config\.d/")]
        # Iterate over the commands; the drop-in must come before the first that could fail
        for index, command in enumerate(commands):
            # Determine if the command is something else
            if base(effective(command.words)) not in FALLIBLE:
                continue
            # Determine if the SSH drop-in comes later, or never
            if not drop_in or drop_in[0] > index:
                failures.append("ssh: the sshd drop-in must come before '%s' in %s, or its failure would leave the "
                                "installer's SSH settings" % (command.text(), describe(script)))
            break
        return


def check_lab_key(scripts, path, failures):
    """One %post --nochroot --erroronfail section adds the ISO's SSH public keys, if any, to root's authorized_keys (lab VM)."""
    # Determine if the file itself holds a public key; the repository is public
    with open(path, encoding="utf-8") as handle:
        if PUBLIC_KEY.search(handle.read()):
            failures.append("key: the file holds an SSH public key; keys belong on the ISO, never in this public repository")
    sections = [s[0] for s in scripts if s[0].type == KS_SCRIPT_POST and KEY_FILE in script_text(s[0])]
    # Determine if there isn't exactly one section
    if len(sections) != 1:
        failures.append("key: %d %%post sections read %s, expected 1" % (len(sections), KEY_FILE))
        return
    script = sections[0]
    # Determine if the section runs in the new system, where the ISO's files aren't, or may fail unnoticed, or isn't bash
    if script.inChroot or not script.errorOnFail or shell_of(script.interp) != "bash":
        failures.append("key: %s must have --nochroot, --erroronfail and --interpreter=/usr/bin/bash" % describe(script))
        return
    # Determine if the fingerprints it prints aren't kept on the installed system
    if script.logfile != KEY_LOG:
        failures.append("key: %s logs to %r, expected --log=%s, which keeps the key's fingerprint" % (describe(script), script.logfile, KEY_LOG))
    # Determine if no chroot %post before it expires root's password
    if not [s for s in scripts if s[0].type == KS_SCRIPT_POST and s[0].inChroot and s[0].lineno < script.lineno
            and [c for c in s[1] or [] if is_expiry(effective(c.words), "root")]]:
        failures.append("key: %s must come after the %%post with 'chage -d 0 root', or a failure in it would leave "
                        "root's published password unexpired" % describe(script))
    text = script_text(script)
    problems = guard_command_problems(text)
    # Determine if the section runs commands by path, or ones worked out at run time
    if problems:
        failures.extend("key: %s %s" % (describe(script), problem) for problem in problems)
        return
    # Iterate over the cases: (description, the ISO's key file, authorized_keys before and after, should fail)
    # and the command that fails in the installed system, if any; then root's password afterwards, as (locked, expired)
    for description, keys, before, after, should_fail, fail, password in (
            ("no key", None, None, None, False, None, EXPIRED),
            ("two keys", GOOD_KEY + OTHER_KEY, None, GOOD_KEY + OTHER_KEY, False, None, LOCKED),
            ("a key, and one already there", GOOD_KEY, OTHER_KEY, OTHER_KEY + GOOD_KEY, False, None, LOCKED),
            ("a key, and one already there with no newline", GOOD_KEY, OTHER_KEY.rstrip("\n"), OTHER_KEY + GOOD_KEY,
             False, None, LOCKED),
            ("a damaged key", BAD_KEY, None, None, True, None, EXPIRED),
            ("a damaged key with no newline", JUNK, None, None, True, None, EXPIRED),
            ("a good key with no newline", GOOD_KEY.rstrip("\n"), None, GOOD_KEY.rstrip("\n"), False, None, LOCKED),
            ("an empty key file", "", None, None, False, None, EXPIRED),
            ("an authorized_keys that can't be written", GOOD_KEY, FOLDER, None, True, None, EXPIRED),
            ("a lock that fails", GOOD_KEY, None, GOOD_KEY, True, "usermod", EXPIRED),
            ("a change of the expiry that fails", GOOD_KEY, None, GOOD_KEY, True, "chage", (True, True)),
            ("two keys appended as only the first", GOOD_KEY + OTHER_KEY, None, GOOD_KEY, True, APPEND, EXPIRED)):

        code, found, mode, folder_mode, logged, state = run_key_section(text, keys, before, fail)
        # Determine if root's password is left in another state; a usable published password is the worst
        if state != password:
            failures.append("key: with %s, root's password is %s, expected %s"
                            % (description, password_words(state), password_words(password)))
        # Determine if the section failed or passed wrongly
        if (code != 0) != should_fail:
            failures.append("key: with %s, %s exits %s" % (description, describe(script), code))
        # ElseIf determine if authorized_keys is wrong
        elif found != after:
            failures.append("key: with %s, root's authorized_keys is %r, expected %r" % (description, found, after))
        # ElseIf determine if its permissions, or a new folder's, are wrong
        elif found is not None and (mode != 0o600 or (before is None and folder_mode != 0o700)):
            failures.append("key: with %s, authorized_keys is %o and its folder %o, expected 600 and 700"
                            % (description, mode, folder_mode))
        # ElseIf determine if it doesn't log each key's fingerprint, or that there's none
        elif not should_fail and not logs_keys(logged, keys):
            failures.append("key: with %s, %s logs %r, expected each key's fingerprint, or 'none' for no key"
                            % (description, describe(script), logged))


def check_guest_firmware(handler, failures):
    """A guest kickstart with its own layout must work on BIOS and UEFI guests.

    virt-install makes BIOS guests unless told otherwise, and a fixed
    /boot/efi partition stops a BIOS install ("needs a 1MiB biosboot
    partition"); a fixed biosboot partition does the same to a UEFI one. The
    reqpart command lets the installer add whichever the firmware needs.
    """
    # Set custom if the file has its own layout; autopart adds the firmware partitions itself
    custom = handler.partition.partitions or handler.logvol.lvList
    # Determine if the layout lacks reqpart
    if custom and not handler.reqpart.reqpart:
        # Layout lacks reqpart; record the failure
        failures.append("firmware: the file has its own partitions but no 'reqpart', so it installs "
                        "on only one kind of firmware (BIOS or UEFI); add 'reqpart'")
    # Iterate over the partitions; fail any that fixes the firmware
    for part in handler.partition.partitions:
        kind = (part.fstype or "").lower()
        # Determine if the partition works on only one kind of firmware
        if part.mountpoint in ("/boot/efi", "biosboot") or kind in ("efi", "biosboot"):
            # Partition fixes the firmware; record the failure
            failures.append("firmware: 'part %s' (fstype %s) works on only one kind of firmware; "
                            "remove it and use 'reqpart'" % (part.mountpoint, part.fstype or "none"))


def cmd_lint(version, path):
    """Run the policy and regression checks; return 1 on any failure."""
    # Control variables
    failures = []
    scripts = []
    handler = parse(version, path)
    lines = read_lines(path)
    # Iterate over the script sections; tokenize the shell ones, keep the others as None
    for script in handler.scripts:
        # Determine if the section is not a shell script
        if shell_of(script.interp) == "skip":
            scripts.append((script, None, None))
            continue
        commands, error = analyse(script)
        # Determine if the tokenizer can't follow the script; fail closed
        if commands is None:
            failures.append("parse: can't follow %s (%s); the shell checks fail closed"
                            % (describe(script), error))
        scripts.append((script, commands, error))
    posts = [s for s in scripts if s[0].type == KS_SCRIPT_POST]
    all_commands = [c for _s, commands, _e in scripts for c in commands or []]

    # Policy: every account with a password expires it; list those accounts
    accounts = []
    # Determine if root has a password and is not locked
    if handler.rootpw.password and not handler.rootpw.lock:
        accounts.append("root")
    # Iterate over the users; add each one with a password that is not locked
    for user in handler.user.userList:
        if user.password and not user.lock:
            accounts.append(user.name)
    # Iterate over the accounts; fail any whose expiry is missing or could fail unnoticed
    for name in accounts:
        failures.extend(chage_problems(name, posts))
    # The key section's lock replaces root's hash with "!", which sets no password; check_lab_key runs it
    key_locks = {i for s, commands, _e in scripts if is_key_section(s) and commands
                 for i in key_exempt(commands) if [c for c in commands if id(c) == i and c.words == KEY_LOCK]}
    # Iterate over the commands; fail any that sets, removes or unlocks a password
    for command in all_commands:
        label = None if id(command) in key_locks else password_setter(effective(command.words))
        if label:
            failures.append("policy: a script sets a password with '%s'; use the user or rootpw "
                            "command and 'chage -d 0' instead" % label)
    # Iterate over the commands; fail any whose effect the checks can't follow (eval, source, trap and the like)
    for command in all_commands:
        name = base(effective(command.words))
        if name in UNANALYSABLE:
            failures.append("shell: a script runs '%s' ('%s'), which the checks can't follow, so "
                            "they can't vouch for it" % (name, command.text()))
    # Iterate over the scripts the tokenizer can't read; fall back to a text search
    for script, commands, _error in scripts:
        if commands is None and re.search(r"\b(chpasswd|newusers)\b|--stdin\b", script_text(script)):
            failures.append("policy: %s may set a password (chpasswd, newusers or --stdin)"
                            % describe(script))

    # Install sources use HTTPS; collect every url and repo source
    urls = [("url", handler.url.url), ("url", handler.url.mirrorlist),
            ("url", handler.url.metalink)]
    for repo in handler.repo.repoList:
        for value in (repo.baseurl, repo.mirrorlist, repo.metalink):
            urls.append(("repo " + repo.name, value))
    # Iterate over the sources; fail any URL that is not HTTPS
    for where, value in urls:
        if value and "://" in value and not value.startswith("https://"):
            failures.append("https: %s uses '%s'" % (where, value))

    # The AppStream repo points at AppStream, not BaseOS; iterate over the repos to check it
    for repo in handler.repo.repoList:
        if repo.name.lower() == "appstream":
            source = repo.baseurl or repo.mirrorlist or repo.metalink or ""
            if "appstream" not in source.lower():
                failures.append("appstream: repo AppStream points at '%s'" % source)

    # Firewall commands: firewall-offline-cmd has no --permanent, and firewalld isn't running in %post
    if any(base(effective(c.words)) == "firewall-offline-cmd" and "--permanent" in c.words
           for c in all_commands):
        failures.append("firewall: 'firewall-offline-cmd --permanent' (no such option)")
    if any(base(effective(c.words)) == "firewall-cmd"
           for s, commands, _e in posts if s.inChroot for c in commands or []):
        failures.append("firewall: 'firewall-cmd' in %post (firewalld isn't running; use "
                        "firewall-offline-cmd)")

    # Single-instance commands that silently replace each other; find duplicate services lines
    services = [n for n, l in enumerate(lines, 1) if re.match(r"^\s*services\b", l)]
    if len(services) > 1:
        failures.append("duplicate: %d 'services' lines (lines %s); only the last is used"
                        % (len(services), ", ".join(map(str, services))))
    # Find duplicate network lines; lines with --device configure separate devices
    networks = [n for n, l in enumerate(lines, 1)
                if re.match(r"^\s*network\b", l) and "--device" not in l]
    if len(networks) > 1:
        failures.append("duplicate: %d 'network' lines without --device (lines %s)"
                        % (len(networks), ", ".join(map(str, networks))))

    # Line endings are LF: a CR would reach the %post interpreter as part of each command
    with open(path, "rb") as handle:
        if b"\r" in handle.read():
            failures.append("crlf: the file has CR (Windows) line endings; save it with LF endings")

    # The header names the published URL, and no script turns on automatic reboots
    check_url(path, lines, failures)
    check_updates_reboot(scripts, failures)

    # Determine if the file is a guest, not a lab file (whose VM firmware is pinned)
    if not is_lab(path, lines):
        # File is a guest; check that it installs on BIOS and UEFI alike
        check_guest_firmware(handler, failures)

    # A failed command stops the install
    check_errexit(posts, failures)

    # SSH accepts keys only, in a lab file and any other file that isn't opted in by name
    check_ssh(handler, scripts, os.path.basename(path) in PASSWORD_SSH, failures)

    # A lab VM: the update policy, and the human's requirements pinned by file name
    if is_lab(path, lines):
        pins = LAB_PINS.get(os.path.basename(path))
        # Determine if the lab file has no pinned requirements
        if pins is None:
            failures.append("lab: no pinned requirements for '%s', which looks like an OZO Linux Lab "
                            "file (its name, header URL or first header line); add the human's values "
                            "for it to LAB_PINS in Tests/Linux/AlmaLinux/kscheck.py" % os.path.basename(path))
        else:
            check_lab_network(handler, lines, pins, failures)
            check_lab_guard(version, path, lines, scripts, pins, failures)
            check_lab_key(scripts, path, failures)
            check_lab_order(posts, failures)
        # Iterate over the script sections; the SSH and update checks read only bash and sh
        for script, _commands, _error in scripts:
            if shell_of(script.interp) == "skip":
                failures.append("lab: %s runs %s, not bash or sh, so the SSH and update checks "
                                "can't read it" % (describe(script), script.interp))
        check_updates(handler, scripts, failures)
        check_lab_tooling(handler, scripts, failures)

    # Print each failure, one per line
    for failure in failures:
        print(failure)
    # Return 1 if anything failed
    return 1 if failures else 0


def main(argv):
    """Dispatch the subcommand."""
    # Determine which subcommand was given; run it
    if len(argv) == 3 and argv[1] == "version":
        return cmd_version(argv[2])
    if len(argv) == 5 and argv[1] == "extract":
        return cmd_extract(argv[2], argv[3], argv[4])
    if len(argv) == 4 and argv[1] == "lint":
        return cmd_lint(argv[2], argv[3])
    # No valid subcommand; print the usage and return 2
    print(__doc__, file=sys.stderr)
    return 2


# Run the subcommand when called as a script
if __name__ == "__main__":
    sys.exit(main(sys.argv))
