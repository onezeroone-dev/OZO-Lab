"""Helper for run-tests.sh in this folder: parses Debian installer preseed files.

It began as a copy of OZO-Preseed-Library's tests/pscheck.py, when the lab's
preseed moved here (2026-12-09). The library keeps its own copy for its
examples.

The parser follows the Debian installer's own one (debconf-set-selections in
the preseed udeb), which differs from debconf's Perl debconf-set-selections:
only lines that start with "#" in column 1 are comments; comment and blank
lines are removed before continuation lines are joined; leading whitespace is
stripped from every line; and a trailing backslash joins a line to the next
with one space.

The shell command settings are read by a small shell reader (tokens and
split_commands). It is a heuristic against honest mistakes, not a full shell
parser: where it meets a construct it can't follow (case, here-documents,
function definitions, eval and the like), the checks fail closed and say so,
rather than guess.

Subcommands:
  version FILE          Print the Debian codename (for example trixie) taken
                        from the file's "# Version : Debian N (codename)"
                        header, checked against mirror/suite.
  extract FILE DIR      Write each shell command setting (preseed/early_command,
                        partman/early_command, preseed/late_command and
                        preseed/include_command) to DIR, one file per
                        setting, and print "sh <path>" for each.
  lint FILE             Run the policy and regression checks; print one line
                        per failure and exit 1 if there are any.

Run it with "python3 -I" so nothing is imported from the current directory.
"""

import collections
import datetime
import functools
import ipaddress
import os
import posixpath
import re
import shutil
import signal
import subprocess
import sys
import tempfile

# Debian releases the checks know, by major version
CODENAMES = {"12": "bookworm", "13": "trixie", "14": "forky"}

# Types the installer and debconf accept
KNOWN_TYPES = ("select", "boolean", "string", "multiselect", "note",
               "password", "text", "title", "error", "seen")

# Settings that hold shell commands, and the file names they're extracted to
COMMAND_SETTINGS = {
    "preseed/early_command": "preseed-early_command.sh",
    "partman/early_command": "partman-early_command.sh",
    "preseed/late_command": "preseed-late_command.sh",
    "preseed/include_command": "preseed-include_command.sh",
}

# Settings that load other preseed files or scripts, which the checks never see
UNCHECKED_SOURCES = ("preseed/include", "preseed/include_command", "preseed/run")

# The human's requirements for each preseed, by file name. The other checks
# only test that the file agrees with itself; these catch a change made
# consistently everywhere. A lab preseed (see is_lab) with no entry here fails,
# so a renamed copy of the lab file can't drop its requirements.
LAB_PREFIX = "ozo-linux-lab-"
REQUIREMENTS = {
    "ozo-linux-lab-debian-13-vm.cfg": {
        "netcfg/disable_autoconfig": "true",
        "netcfg/get_ipaddress": "172.16.1.4",
        "netcfg/get_netmask": "255.255.255.0",
        "netcfg/get_gateway": "172.16.1.1",
        "netcfg/get_nameservers": "1.1.1.1",
        "netcfg/get_hostname": "ozo-lab-debian13",
        "netcfg/hostname": "ozo-lab-debian13",
    },
}

# Commands that set, remove or unlock a password outside the passwd/*
# settings, inside a script run by sh -c and the like; they would escape the
# "chage -d 0" policy. Plain commands are checked with password_setter. The
# prefix allows a full path (/usr/sbin/chpasswd), and "-p" may have its value
# attached.
_START = r"(^|[\s;&|(`'\"/])"
PASSWORD_SETTERS = (
    (_START + r"(chpasswd|newusers)\b", "chpasswd or newusers"),
    (_START + r"passwd\s+(\S+\s+)*--stdin\b", "passwd --stdin"),
    (_START + r"passwd\s+(\S+\s+)*(-[A-Za-z]*[du]\S*|--delete|--unlock)(\s|$)", "passwd -d or -u"),
    (_START + r"usermod\s+(\S+\s+)*(-[A-Za-z]*[pU]\S*|--password|--unlock)(\s|=|$)", "usermod -p or -U"),
    (_START + r"useradd\s+(\S+\s+)*(-[A-Za-z]*p\S*|--password)(\s|=|$)", "useradd -p"),
)

# Commands that change passwords or password ageing; none may run after the
# chage (the same list as the kickstart library's)
PASSWORD_COMMANDS = ("passwd", "chage", "chpasswd", "chgpasswd", "usermod", "useradd", "newusers",
                     "lpasswd", "lchage", "lusermod", "pwconv", "pwunconv", "vipw", "pwck")
PASSWORD_WORD = re.compile(r"(^|[\s;&|(`])(\S*/)?(" + "|".join(PASSWORD_COMMANDS) + r")($|[\s;&|)`])")

# Commands whose effect the shell reader can't follow
UNANALYSABLE_COMMANDS = ("eval", ".", "source", "alias", "trap")

# Commands that only wrap another one; skipped to find the command that runs
WRAPPERS = ("in-target", "command", "builtin", "nohup", "sudo", "busybox", "nice", "env")

# SSH and APT configuration; only the checked writes may touch it. Paths are
# normalised (see normalise) before they're matched.
PROTECTED = re.compile(r"(?<![\w.-])(?:/target)?/etc/(?:ssh|apt/apt\.conf(?:\.d)?)(?=/|$|[^\w.-])")
SSH_DROPIN = re.compile(r"^/target/etc/ssh/sshd_config\.d/[^/]+\.conf$")
APT_FILE = re.compile(r"^/target/etc/apt/apt\.conf\.d/[^/]+$")

# Package and unit names of the automatic updates; no command may name them
UPDATES_NAMES = re.compile(r"unattended-upgrade|apt-daily")

# Deprecated sshd keywords and the keyword sshd reads them as
SSH_ALIASES = {"challengeresponseauthentication": "kbdinteractiveauthentication"}

# APT keys the late_command APT file may set; any other key fails, because
# some (APT::Periodic::Enable, Package-Blacklist) quietly stop updates
APT_KEYS = {key.lower(): key for key in (
    "APT::Periodic::Update-Package-Lists",
    "APT::Periodic::Download-Upgradeable-Packages",
    "APT::Periodic::Unattended-Upgrade",
    "APT::Periodic::AutocleanInterval",
    "APT::Periodic::CleanInterval",
    "APT::Periodic::Verbose",
    "Unattended-Upgrade::Automatic-Reboot",
    "Unattended-Upgrade::Remove-Unused-Dependencies",
    "Unattended-Upgrade::Remove-Unused-Kernel-Packages",
    "Unattended-Upgrade::Mail",
    "Unattended-Upgrade::MailReport",
    "Unattended-Upgrade::SyslogEnable",
    "Unattended-Upgrade::Verbose",
)}

# The answers a lab file's guard must take back when it refuses an install, and to what, so the installer asks before it partitions
UNDONE = {
    "partman-auto/method": "",
    "partman/confirm": "false",
    "partman/confirm_nooverwrite": "false",
    "partman-lvm/confirm": "false",
    "partman-lvm/confirm_nooverwrite": "false",
    "partman-lvm/device_remove_lvm": "false",
    "partman-md/device_remove_md": "false",
}

# MB of the disk kept back for the partition table, partition alignment and LVM's own data, rounded up generously
LAYOUT_OVERHEAD_MB = 16

# The only other partman settings a lab file may have: none lets partitioning run unasked once the guard has emptied partman-auto/method
HARMLESS_PARTMAN = (
    "partman/choose_partition", "partman/default_filesystem", "partman/early_command", "partman/mount_style",
    "partman-auto/choose_recipe", "partman-auto/disk", "partman-auto/expert_recipe",
    "partman-auto-lvm/guided_size", "partman-auto-lvm/new_vg_name",
    "partman-partitioning/choose_label", "partman-partitioning/confirm_write_new_label", "partman-partitioning/default_label",
)

# Tools the disk guard may use besides sleep, logger, debconf-set and the shell's built-ins
DISK_QUESTIONS = ("partman-auto/disk", "grub-installer/bootdev")

# What a lab guard logs with logger once it has named the disk it chose, followed by "/dev/<name>,"; the install's logs keep it
CHOSEN_LOG = "The OS disk is"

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

GUARD_TOOLS = ("awk", "cat", "cut", "expr", "grep", "head", "ls", "sed", "tail", "tr", "wc")
GUARD_TIMEOUT = 10

# Good sleeps the guard must get through before the checks believe it waits for good
WAIT_ROUNDS = 20

# The SMBIOS strings (system vendor and product name) of a Hyper-V virtual machine
HYPERV = ("Microsoft Corporation", "Virtual Machine")

# The file in the installer that holds the ISO's optional SSH public keys; and, for the tests, keys
# that the ssh-keygen stub takes for good ones and for a damaged one (none is a real key)
KEY_FILE = "/ozo-root-keys.cfg"
GOOD_KEY = "ssh-ed25519 GOODKEY1 ozo-lab-operator\n"
OTHER_KEY = "ssh-ed25519 GOODKEY2 ozo-lab-operator\n"
BAD_KEY = "ssh-ed25519 DAMAGED ozo-lab-operator\n"
JUNK = "junk"

# The stub: like ssh-keygen -lf -, it prints a line for each good key, skips the bad ones, and fails only if none is good
KEYGEN_STUB = """#!/bin/sh
found=0
while read -r type key _comment || test -n "$type"; do
    case $key in
        GOODKEY*) echo "256 SHA256:$key"; found=1;;
    esac
done
test "$found" -eq 1 || exit 255
"""

# The only password commands allowed after root's expiry, and only in the key block once the ISO's
# key is written: lock root's password by replacing its hash with "!" (usermod -L would keep the
# published hash behind the "!", for an unlock to bring back), then lift the expiry by emptying
# the last change (a date would depend on the installer's clock). check_lab_key runs them on a
# fake shadow file, to prove the order and that every other case leaves the password expired.
KEY_LOCK = ["chroot", "/target", "usermod", "-p", "!", "root"]
KEY_UNEXPIRE = ["chroot", "/target", "chage", "-d", "-1", "root"]

# Root's line in the fake shadow file: a password, expired (last changed on day 0), never too old
SHADOW_ROOT = "root:$6$salt$hash:0:0:99999:7:::\n"

# Stubs for the fake installed system at {target}, run by the chroot stub: "usermod -p ! root" and
# "chage -d -1 root", and the older "usermod -L root" (which keeps the hash behind a "!") and
# "chage -d <date> root", on {target}/etc/shadow; each fails as told by a file named after it
SHADOW_STUB = """#!/bin/sh
PATH='{bin}'
test ! -e '{target}/../fail-{name}' || exit 1
shadow='{target}/etc/shadow'
case "$#:$*" in
    {pattern}) ;;
    *) echo "{name} stub: unexpected arguments: $*" >&2; exit 2 ;;
esac
awk -F: -v OFS=: -v value="$2" '{program}' "$shadow" > "$shadow.new" && mv "$shadow.new" "$shadow"
"""
SHADOW_STUBS = {
    "usermod": ('"2:-L root"|"3:-p ! root"',
                '$1 == "root" { if (value == "!") $2 = "!"; else if ($2 !~ /^!/) $2 = "!" $2 } 1'),
    "chage": ('"3:-d "*" root"', '$1 == "root" { $3 = (value == "-1" ? "" : value) } 1'),
}

# The date stub: the installer's clock at its worst, never set, so "date +%F" gives 1970-01-01 (day 0)
DATE_STUB = """#!/bin/sh
test "$*" = '+%F' || exit 125
echo 1970-01-01
"""

# Root's password after the key block, as (locked, expired): with the ISO's key, locked and not
# expired; with none, or after a failure, as late_command left it; and FOLDER, for an
# authorized_keys that is a folder and so can't be written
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

# Shell operators, longest first, and the ones that separate commands or redirect
OPERATORS = ("<<-", "&&", "||", ";;", "<<", ">>", "<&", ">&", "<>", ">|",
             ";", "&", "|", "(", ")", "<", ">")
SEPARATORS = (";", "&&", "||", "|", "&", ";;")
REDIRECTIONS = ("<<-", "<<", ">>", "<&", ">&", "<>", ">|", "<", ">")

# Compound-command words: what opens a level, and what each closer closes
OPENERS = ("if", "while", "until", "for", "{")
CONTINUERS = ("then", "do", "else", "elif")
CLOSERS = {"fi": ("if",), "done": ("while", "until", "for"), "}": ("{",)}

# A shell token: an operator or a word (quotes removed, substitutions kept as written)
Token = collections.namedtuple("Token", "op text quoted expands")


class ShellError(ValueError):
    """A shell construct the reader can't analyse."""


class Command:
    """A simple command, or a compound one ("if", "while", "until", "for", "{", "(")."""

    def __init__(self, kind, before, depth):
        self.kind = kind
        self.before = before
        self.after = "close"
        self.depth = depth
        self.words = []
        self.tokens = []
        self.redirects = []
        self.children = []
        self.start = 0
        # The compound command it's directly inside (None at the top level), and which part of it:
        # "cond" for an if's or loop's condition, then "then", "else", "elif", "elif-then" or "do"; "body" for the rest
        self.parent = None
        self.branch = None


class Preseed:
    """A parsed preseed file: its raw lines, settings and header."""

    def __init__(self, path):
        self.path = path
        with open(path, "rb") as handle:
            data = handle.read()
        self.has_cr = b"\r" in data
        self.raw = data.decode("utf-8").replace("\r", "").split("\n")
        self.problems = []
        self.settings = {}
        self.duplicates = []
        self.header = [line for line in self.raw if line.startswith("#")]
        self.shell_errors = {}
        self._commands = {}
        self._parse()

    def _parse(self):
        """Join and split the settings the way the Debian installer does."""
        # Control variables
        multiline = ""
        start = 0
        # Iterate over the lines; skip comments and blank lines, as the installer does before joining
        for number, line in enumerate(self.raw, 1):
            # Determine if the line is a comment or blank
            if line.startswith("#") or line.strip() == "":
                # Line is a comment or blank; skip it
                continue
            line = line.lstrip()
            # Determine if the line continues on the next one
            if line.endswith("\\"):
                # Line continues; remember where the setting started and join it
                if not multiline:
                    start = number
                part = re.sub(r"\s*\\$", "", line)
                multiline = f"{multiline} {part}" if multiline else part
                continue
            # Determine if this line ends a continued setting
            if multiline:
                # Line ends a continued setting; join it to the earlier lines
                line = f"{multiline} {line}"
                multiline = ""
            else:
                # Line is a whole setting; it starts here
                start = number
            self._add(start, line)
        # Determine if the file ends in the middle of a continued setting
        if multiline:
            self.problems.append(f"parse: the setting that starts on line {start} ends with a backslash at the end of the file")
            self._add(start, multiline)

    def _add(self, number, line):
        """Split one joined setting line into owner, question, type and value."""
        fields = line.split(None, 3)
        # Determine if the line has too few fields
        if len(fields) < 3:
            self.problems.append(f"parse: line {number} isn't '<owner> <question> <type> [<value>]': {line[:60]}")
            return
        owner, question, kind = fields[0], fields[1], fields[2]
        value = fields[3] if len(fields) > 3 else ""
        # Determine if the type is unknown
        if kind not in KNOWN_TYPES:
            self.problems.append(f"parse: line {number}: unknown type '{kind}' for {question}")
        # Determine if the question was set before
        if question in self.settings:
            self.duplicates.append((question, self.settings[question][3], number))
        self.settings[question] = (owner, kind, value, number)

    def get(self, question, default=None):
        """Return a setting's value, or the default if it isn't set."""
        return self.settings[question][2] if question in self.settings else default

    def commands(self, question):
        """Return the commands of a shell command setting, or None if the shell reader can't analyse it."""
        # Determine if the setting hasn't been read yet
        if question not in self._commands:
            # Try to read it
            try:
                self._commands[question] = split_commands(self.get(question, ""))
                # Success
            except ShellError as error:
                # Failure; remember why, for check_shell to report
                self._commands[question] = None
                self.shell_errors[question] = str(error)
        return self._commands[question]

    def header_field(self, name):
        """Return the value of a "# Name : value" header line, or None."""
        # Iterate over the header lines; return the first that names the field
        for line in self.header:
            match = re.match(r"^#\s*" + re.escape(name) + r"\s*:\s*(.*?)\s*$", line, re.IGNORECASE)
            if match:
                return match.group(1)
        return None


def version(preseed):
    """Return the codename from the header, checked against mirror/suite; raise ValueError if it's wrong."""
    field = preseed.header_field("Version")
    # Determine if the header has no version line
    if field is None:
        raise ValueError("no '# Version : Debian N (codename)' header line")
    match = re.match(r"^Debian\s+(\d+)\s+\((\w+)\)$", field)
    # Determine if the version line has the wrong form
    if not match:
        raise ValueError(f"header version '{field}' isn't 'Debian N (codename)'")
    number, codename = match.group(1), match.group(2)
    # Determine if the release is unknown
    if number not in CODENAMES:
        raise ValueError(f"header says Debian {number}, which the checks don't know (known: {', '.join(sorted(CODENAMES))})")
    # Determine if the codename doesn't match the release
    if CODENAMES[number] != codename:
        raise ValueError(f"header says Debian {number} ({codename}), but Debian {number} is {CODENAMES[number]}")
    suite = preseed.get("mirror/suite")
    # Determine if mirror/suite is missing
    if suite is None:
        raise ValueError("no mirror/suite setting, so the release can't be checked")
    # Determine if mirror/suite names another release
    if suite != codename:
        raise ValueError(f"header says {codename} but mirror/suite is '{suite}'")
    return codename


def _skip_single(text, index):
    """Return the index after the single-quoted string that starts at index."""
    end = text.find("'", index + 1)
    # Determine if the quote is never closed
    if end < 0:
        raise ShellError("an unterminated single quote")
    return end + 1


def _skip_double(text, index):
    """Return the index after the double-quoted string that starts at index."""
    index += 1
    # Iterate over the characters until the closing quote
    while index < len(text):
        char = text[index]
        # Determine what the character starts
        if char == "\\":
            index += 2
        elif char == '"':
            return index + 1
        elif text.startswith("$(", index):
            index = _skip_substitution(text, index)
        elif char == "`":
            index = _skip_backquote(text, index)
        else:
            index += 1
    raise ShellError("an unterminated double quote")


def _skip_backquote(text, index):
    """Return the index after the backquoted command that starts at index."""
    index += 1
    # Iterate over the characters until the closing backquote
    while index < len(text):
        # Determine if the character is an escape or the closing backquote
        if text[index] == "\\":
            index += 2
            continue
        if text[index] == "`":
            return index + 1
        index += 1
    raise ShellError("an unterminated backquote")


def _skip_substitution(text, index):
    """Return the index after the "$(...)" or "$((...))" that starts at index."""
    depth = 0
    index += 1
    # Iterate over the characters until the parentheses balance
    while index < len(text):
        char = text[index]
        # Determine what the character starts or ends
        if char == "\\":
            index += 2
            continue
        if char == "'":
            index = _skip_single(text, index)
            continue
        if char == '"':
            index = _skip_double(text, index)
            continue
        if char == "`":
            index = _skip_backquote(text, index)
            continue
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
            # Determine if the substitution ends here
            if depth == 0:
                return index + 1
        index += 1
    raise ShellError("an unterminated '$('")


def tokens(text):
    """Return the shell tokens of a command line.

    Quotes are removed from words; "$(...)", "${...}" and backquotes are kept
    as written, and the word is marked as expanding. An unquoted "#" at the
    start of a word starts a comment, as in the shell. Raises ShellError for
    an unterminated quote or substitution.
    """
    result = []
    word = None
    quoted = False
    expands = False
    index = 0
    # flush function; end the current word
    def flush():
        nonlocal word
        # Determine if a word is being collected
        if word is not None:
            result.append(Token(False, "".join(word), quoted, expands))
            word = None
    # Iterate over the characters
    while index < len(text):
        char = text[index]
        # Determine if the character is a blank, which ends a word
        if char in " \t":
            flush()
            index += 1
            continue
        # Determine if the character is a newline, which separates commands
        if char == "\n":
            flush()
            result.append(Token(True, ";", False, False))
            index += 1
            continue
        # Determine if the character starts a comment
        if char == "#" and word is None:
            newline = text.find("\n", index)
            index = len(text) if newline < 0 else newline
            continue
        # Determine if the character starts an operator
        if char in "&|;<>()":
            number = ""
            # Determine if the word before it is a file descriptor number, such as the 2 in 2>
            if word is not None and char in "<>" and not quoted and not expands and "".join(word).isdigit():
                number = "".join(word)
                word = None
            else:
                flush()
            operator = next(op for op in OPERATORS if text.startswith(op, index))
            result.append(Token(True, number + operator, False, False))
            index += len(operator)
            continue
        # Determine if a new word starts here
        if word is None:
            word = []
            quoted = False
            expands = False
        # Determine what the character is in the word
        if char == "\\":
            # Determine if the backslash ends the text
            if index + 1 >= len(text):
                raise ShellError("a backslash at the end of the command")
            word.append(text[index + 1])
            quoted = True
            index += 2
        elif char == "'":
            end = _skip_single(text, index)
            word.append(text[index + 1:end - 1])
            quoted = True
            index = end
        elif char == '"':
            end = _skip_double(text, index)
            inner = text[index + 1:end - 1]
            word.append(re.sub(r'\\([$`"\\])', r"\1", inner))
            quoted = True
            expands = expands or "$" in inner or "`" in inner
            index = end
        elif text.startswith("$(", index):
            end = _skip_substitution(text, index)
            word.append(text[index:end])
            expands = True
            index = end
        elif text.startswith("${", index):
            end = text.find("}", index)
            # Determine if the expansion is never closed
            if end < 0:
                raise ShellError("an unterminated '${'")
            word.append(text[index:end + 1])
            expands = True
            index = end + 1
        elif char == "`":
            end = _skip_backquote(text, index)
            word.append(text[index:end])
            expands = True
            index = end
        else:
            expands = expands or (char == "$" and index + 1 < len(text) and re.match(r"[\w@*#?$!-]", text[index + 1]) is not None)
            word.append(char)
            index += 1
    flush()
    return result


def split_commands(text):
    """Split a shell command line into commands, in the order they start.

    Each Command has its words (quotes removed), redirections, the operators
    before and after it, and how deeply it's nested. Compound commands ("if",
    "while", "until", "for", "{" and "(") are listed too, before the commands
    inside them, which are also in their "children". A heuristic, not a full
    shell parser: raises ShellError for what it can't follow (case,
    here-documents, function definitions, unbalanced keywords).
    """
    commands = []
    stack = []
    branches = []
    depth = 0
    current = None
    last = None
    before = "start"
    words = tokens(text)
    index = 0

    # make function; return a new command, recording the compound command it's in and which part of it
    def make(kind):
        command = Command(kind, before, depth)
        command.parent = stack[-1] if stack else None
        command.branch = branches[-1] if branches else None
        return command

    # Iterate over the tokens
    while index < len(words):
        token = words[index]
        index += 1
        # Determine if the token is an operator
        if token.op:
            operator = token.text
            bare = operator.lstrip("0123456789")
            # Determine if the operator separates commands
            if operator in SEPARATORS:
                # Separator; close the current command and record the separator on both sides
                if current is not None:
                    commands.append(current)
                    last = current
                    current = None
                if last is not None:
                    last.after = operator
                    last = None
                before = operator
                continue
            # Determine if the operator is a redirection
            if bare in REDIRECTIONS:
                # Determine if it's a here-document
                if bare.startswith("<<"):
                    raise ShellError("a here-document ('<<')")
                # Determine if no file name follows
                if index >= len(words) or words[index].op:
                    raise ShellError(f"'{operator}' with no file name after it")
                holder = current or last
                # Determine if the redirection starts a command of its own
                if holder is None:
                    current = make("simple")
                    holder = current
                holder.redirects.append((operator, words[index]))
                index += 1
                continue
            # Determine if the operator opens a subshell
            if operator == "(":
                # Determine if it follows a word, as in a function definition
                if current is not None or last is not None:
                    raise ShellError("a function definition, or a '(' inside a command")
                entry = make("(")
                commands.append(entry)
                entry.start = len(commands)
                stack.append(entry)
                branches.append("body")
                depth += 1
                before = "("
                continue
            # Operator closes a subshell; close the current command too
            if current is not None:
                commands.append(current)
                current = None
            # Determine if no subshell is open
            if not stack or stack[-1].kind != "(":
                raise ShellError("a ')' with no matching '(' (a case pattern?)")
            entry = stack.pop()
            branches.pop()
            entry.children = commands[entry.start:]
            depth -= 1
            last = entry
            before = ")"
            continue
        word = token.text
        # Determine if the word is at the start of a command, where keywords count
        if current is None and not token.quoted:
            # Determine if a word follows a closed compound command
            if last is not None and word not in CLOSERS and word not in CONTINUERS:
                raise ShellError(f"'{word}' straight after a compound command")
            # Determine if the word is "case"
            if word == "case":
                raise ShellError("'case'")
            # Determine if the word opens a compound command
            if word in OPENERS:
                entry = make(word)
                commands.append(entry)
                entry.start = len(commands)
                stack.append(entry)
                branches.append("cond" if word in ("if", "while", "until") else "do" if word == "for" else "body")
                depth += 1
                before = word
                last = None
                # Determine if it's a for loop; skip its variable and word list, up to "do"
                if word == "for":
                    # Iterate over the tokens until "do"
                    while index < len(words) and (words[index].op or words[index].text != "do"):
                        index += 1
                    # Determine if there's no "do"
                    if index >= len(words):
                        raise ShellError("a 'for' with no 'do'")
                    index += 1
                    before = "do"
                continue
            # Determine if the word continues a compound command
            if word in CONTINUERS:
                # Determine if a compound command is open; "then" after "elif" starts that elif's part, not the if's
                if branches:
                    branches[-1] = "elif-then" if word == "then" and branches[-1] == "elif" else word
                before = word
                last = None
                continue
            # Determine if the word closes a compound command
            if word in CLOSERS:
                # Determine if it doesn't match what's open
                if not stack or stack[-1].kind not in CLOSERS[word]:
                    raise ShellError(f"an unmatched '{word}'")
                entry = stack.pop()
                branches.pop()
                entry.children = commands[entry.start:]
                depth -= 1
                last = entry
                before = word
                continue
        # Word belongs to a simple command; start one if needed
        if current is None:
            current = make("simple")
        current.words.append(word)

        current.tokens.append(token)
    # Determine if a command is left at the end
    if current is not None:
        commands.append(current)
        last = current
    # Determine if a compound command is never closed
    if stack:
        raise ShellError(f"an unclosed '{stack[-1].kind}'")
    # Determine if the last command ends the text
    if last is not None:
        last.after = "end"
    return commands


def leading_assignments(words):
    """Return the number of "NAME=value" words before the command name."""
    count = 0
    # Iterate over the words while each is an assignment
    while count < len(words) and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", words[count]):
        count += 1
    return count


def command_name(words):
    """Return the base name of the command that really runs, and its arguments.

    Skips assignments and wrappers such as in-target, "chroot <dir>", env,
    command and sudo (with their options), so "in-target /usr/sbin/chpasswd"
    gives "chpasswd". Returns (None, []) if nothing is left.
    """
    index = leading_assignments(words)
    # Iterate over the wrappers
    while index < len(words):
        base = os.path.basename(words[index])
        # Determine if the word is chroot, which takes a directory
        if base == "chroot":
            index += 2
            continue
        # Determine if the word is another wrapper; skip it, its options and its assignments
        if base in WRAPPERS:
            index += 1
            # Iterate over the wrapper's options and assignments
            while index < len(words) and (words[index].startswith("-") or re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", words[index])):
                index += 1
            continue
        return base, words[index + 1:]
    return None, []


def shorten(words, length=60):
    """Return the words joined, shortened for a message."""
    text = " ".join(words)
    return text if len(text) <= length else text[:length - 3] + "..."


def normalise(text):
    """Return text with repeated slashes and "/./" collapsed, and a path that starts with "/" normalised."""
    text = re.sub(r"/{2,}", "/", text)
    # Iterate while a "/./" is left; collapse it
    while "/./" in text:
        text = text.replace("/./", "/")
    return posixpath.normpath(text) if text.startswith("/") else text


def password_setter(words):
    """Return a label if the command sets, removes or unlocks a password, else None.

    The same rule as the kickstart library's: chpasswd, newusers, passwd
    --stdin, -d or -u, useradd -p, and usermod -p or -U. words are the
    command that runs, without wrappers (see command_name).
    """
    name = os.path.basename(words[0]) if words else ""
    # Determine if the command is chpasswd or newusers
    if name in ("chpasswd", "newusers"):
        return name
    # Iterate over the options; long ones, and clusters of short ones such as -pHASH
    for option in words[1:]:
        # Determine if passwd sets (--stdin), removes (-d) or unlocks (-u) a password
        if name == "passwd" and (option in ("--stdin", "--delete", "--unlock") or re.match(r"^-[a-zA-Z]*[du]", option)):
            return "passwd " + option
        # Determine if useradd or usermod sets a password (-p)
        if name in ("useradd", "usermod") and re.match(r"^(--password\b|-[a-zA-Z]*p)", option):
            return f"{name} {option}"
        # Determine if usermod unlocks a password (-U)
        if name == "usermod" and re.match(r"^(--unlock$|-[a-zA-Z]*U)", option):
            return "usermod " + option
    return None


def errexit_change(words):
    """Return True if the command turns errexit on, False if off, None if neither.

    Skips assignments and the command and builtin prefixes, so "command set
    +e" counts; options stop at "--" or the first argument, so "set -- -e"
    only sets the positional parameters.
    """
    words = words[leading_assignments(words):]
    # Iterate while the command starts with command or builtin; skip it
    while words and words[0] in ("command", "builtin"):
        words = words[1:]
    # Determine if the command isn't "set"
    if not words or words[0] != "set":
        return None
    result = None
    index = 1
    # Iterate over the options; the last one about errexit wins
    while index < len(words):
        word = words[index]
        # Determine if the options end here
        if word in ("--", "-") or not word.startswith(("-", "+")):
            break
        if word in ("-o", "+o"):
            # Determine if the option names errexit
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


def ends_shell(words):
    """Return True if the command could end the shell: exit, return, or exec with a command."""
    rest = words[leading_assignments(words):]
    return bool(rest) and (rest[0] in ("exit", "return") or (rest[0] == "exec" and len(rest) > 1))


def chage_target(words):
    """Return the account of an "in-target chage -d 0 <account>" (or chroot /target) command, or None.

    "-d0", "--lastday 0" and "--lastday=0" count too, as in the kickstart library.
    """
    target = words[1:] if words[:1] == ["in-target"] else words[2:] if words[:2] == ["chroot", "/target"] else None
    # Determine if the command is a chage of one account
    if target is None or not target or target[0] != "chage":
        return None
    # Iterate over the forms of "-d 0"; return the account if one matches
    for form in (["-d", "0"], ["-d0"], ["--lastday", "0"], ["--lastday=0"]):
        if len(target) == len(form) + 2 and target[1:-1] == form:
            return target[-1]
    return None


def is_lab(preseed):
    """Return True if the preseed is (or is a copy of) an OZO Linux Lab VM file.

    A lab file is one whose file name or header URL starts with LAB_PREFIX,
    or whose first header line names the OZO Linux Lab.
    """
    url = os.path.basename(preseed.header_field("URL") or "")
    first = preseed.header[0] if preseed.header else ""
    return os.path.basename(preseed.path).startswith(LAB_PREFIX) or url.startswith(LAB_PREFIX) \
        or "ozo linux lab" in first.lower()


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
                end = _skip_substitution(text, index)
                # Success
            except ShellError:
                # Failure; keep the rest, so the caller still reads it
                end = len(text) + 1
            found.append(text[index + 2:end - 1])
            index = end
        elif text[index] == "`":
            # Try to find the closing backquote
            try:
                end = _skip_backquote(text, index)
                # Success
            except ShellError:
                # Failure; keep the rest
                end = len(text) + 1
            found.append(text[index + 1:end - 1])
            index = end
        else:
            index += 1
    return found


def accounts(preseed):
    """Return the accounts that get a password."""
    names = []
    # Determine if root gets a password
    if preseed.get("passwd/root-login", "true") != "false" and (preseed.get("passwd/root-password") or preseed.get("passwd/root-password-crypted")):
        names.append("root")
    # Determine if a regular user gets a password
    if preseed.get("passwd/make-user", "true") != "false" and (preseed.get("passwd/user-password") or preseed.get("passwd/user-password-crypted")):
        names.append(preseed.get("passwd/username") or "<passwd/username is not set>")
    return names


def check_shell(preseed, failures):
    """Every shell command setting is something the shell reader can follow, and nothing loads files the checks can't see."""
    # Iterate over the settings that load other files or scripts
    for question in UNCHECKED_SOURCES:
        # Determine if the setting is used
        if preseed.get(question) is not None:
            failures.append(f"shell: {question} loads files or scripts the checks never see, so they can't vouch for them; put the settings in this file")
    # Iterate over the command settings
    for question in COMMAND_SETTINGS:
        # Determine if the setting is absent
        if preseed.get(question) is None:
            continue
        commands = preseed.commands(question)
        # Determine if the setting can't be read
        if commands is None:
            failures.append(f"shell: {question} has {preseed.shell_errors[question]}, which the checks can't analyse, so they can't vouch for it; write it more simply")
            continue
        # Iterate over the commands
        for command in commands:
            name = command_name(command.words)[0] if command.kind == "simple" else None
            # Determine if the command is one whose effect can't be followed
            if name in UNANALYSABLE_COMMANDS:
                failures.append(f"shell: {question} runs '{name}', which the checks can't follow, so they can't vouch for it")
            # Iterate over the redirections; each must name a fixed file
            for operator, target in command.redirects:
                # Determine if the file name is worked out at run time
                if target.expands:
                    failures.append(f"shell: {question} redirects '{operator}' to '{target.text}', a file name the checks can't work out")


def check_requirements(preseed, failures):
    """The settings the human asked for in this file, found by its file name, have their values; a lab file with none fails."""
    name = os.path.basename(preseed.path)
    required = REQUIREMENTS.get(name)
    # Determine if the file has no pinned requirements
    if required is None:
        # Determine if it's a lab file, which must have them
        if is_lab(preseed):
            failures.append(f"requirements: no pinned requirements for '{name}', which looks like an OZO Linux Lab file (its name, header URL or first header line); add the human's values for it to REQUIREMENTS in Tests/Linux/Debian/pscheck.py")
        return
    # Iterate over the requirements
    for question, value in required.items():
        # Determine if the setting has another value
        if preseed.get(question) != value:
            failures.append(f"requirements: {question} is {preseed.get(question)!r}, expected {value!r}")


def key_blocks(commands):
    """Return the "if test -s <key file>; then ...; fi" commands among late_command's commands."""
    return [command for command in commands
            if command.kind == "if" and command.children and command.children[0].words == ["test", "-s", KEY_FILE]]


def is_key_check(words):
    """Return True for the test that authorized_keys now ends with the ISO's keys: test "$(tail -c ... authorized_keys)" = "$(cat ...)"."""
    return (len(words) == 4 and words[0] == "test" and words[2] == "=" and "tail -c" in words[1]
            and "authorized_keys" in words[1] and words[3].startswith("$(cat "))


def key_exempt(commands):
    """Return the ids of the key block's lock and un-expiry, if each is where its failure can't leave the published password in use.

    Each must appear exactly once in late_command, unconditionally (not
    joined with &&, || or |), as a statement directly in the then-part of
    the first key block, after an equally plain test that authorized_keys
    ends with the ISO's keys. Anywhere else, including after "else" or in a
    nested block, it gets no exemption, so the policy checks fail it.
    """
    # Control variable
    exempt = set()
    blocks = key_blocks(commands)
    # Determine if there's no key block
    if not blocks:
        return exempt

    # plain function; return whether a command is an unconditional statement of the key block's then-part
    def plain(command):
        return (command.kind == "simple" and command.parent is blocks[0] and command.branch == "then"
                and command.before in ("then", ";") and command.after == ";")

    checks = [n for n, c in enumerate(commands) if plain(c) and is_key_check(c.words)]
    # Iterate over the lock and the un-expiry; exempt each that is alone, plain and after the check
    for words in (KEY_LOCK, KEY_UNEXPIRE):
        found = [n for n, c in enumerate(commands) if c.kind == "simple" and c.words == words]
        # Determine if it appears once, plainly, after the check
        if len(found) == 1 and checks and found[0] > checks[0] and plain(commands[found[0]]):
            exempt.add(id(commands[found[0]]))
    return exempt


def check_passwords(preseed, failures):
    """Every account with a password is expired by a reliable top-level chage that runs last in late_command."""
    # Iterate over the password pairs; a mismatch makes the installer ask
    for first, second in (("passwd/root-password", "passwd/root-password-again"), ("passwd/user-password", "passwd/user-password-again")):
        # Determine if the two values differ
        if preseed.get(first) is not None and preseed.get(first) != preseed.get(second):
            failures.append(f"policy: {first} and {second} differ, so the installer would stop and ask")
    # Iterate over the command settings; no other way to set a password
    for question in COMMAND_SETTINGS:
        commands = preseed.commands(question) or []
        # The key block's lock replaces root's hash with "!", which sets no password; check_lab_key runs it
        key_locks = {i for i in (key_exempt(commands) if question == "preseed/late_command" else ())
                     if [c for c in commands if id(c) == i and c.words == KEY_LOCK]}
        # Iterate over the simple commands
        for command in commands:
            # Determine if the command is compound, or the key block's lock
            if command.kind != "simple" or id(command) in key_locks:
                continue
            base, arguments = command_name(command.words)
            label = password_setter([base] + arguments) if base else None
            # Determine if the command sets a password
            if label:
                failures.append(f"policy: {question} sets a password with '{label}'")
            # Iterate over the scripts embedded in its words (sh -c '...', $(...)); search their text
            for word in [word for word in command.words if " " in word or "$(" in word or "`" in word]:
                # Iterate over the password setters
                for pattern, text_label in PASSWORD_SETTERS:
                    # Determine if the embedded script uses this setter
                    if re.search(pattern, word):
                        failures.append(f"policy: {question} sets a password with '{text_label}' in '{shorten([word])}'")
    names = accounts(preseed)
    commands = preseed.commands("preseed/late_command") if preseed.get("preseed/late_command") else []
    # Determine if late_command can't be read; check_shell reports it
    if commands is None:
        # Determine if any account depends on it
        if names:
            failures.append("policy: preseed/late_command can't be analysed, so the checks can't vouch that passwords are expired")
        return
    # Iterate over the accounts; each needs its own chage
    for name in names:
        # Control variables
        errexit = False
        found = None
        problem = None
        blocked = None
        # Iterate over the commands; find a chage that would stop the install if it failed
        for index, command in enumerate(commands):
            # Determine if the command is compound
            if command.kind != "simple":
                continue
            words = command.words
            change = errexit_change(words)
            # Determine if the command changes errexit; "set +e" counts at any depth, "set -e" only at the top
            if change is not None:
                # Determine if it turns errexit off, or on at the top level
                if change is False:
                    errexit = False
                elif command.depth == 0:
                    errexit = True
                continue
            # Determine if the command could end late_command before the chage
            if ends_shell(words):
                blocked = f"policy: '{shorten(words)}' comes before 'in-target chage -d 0 {name}' and could end preseed/late_command before it"
                continue
            # Determine if the command is a chage of this account, run in the installed system
            if chage_target(words) != name:
                continue
            # Determine if it's nested, or conditional on another command
            if command.depth > 0 or command.before not in ("start", ";") or command.after not in ("end", ";"):
                problem = f"policy: 'in-target chage -d 0 {name}' is nested in a compound command or joined with &&, || or |, so its failure could be hidden"
                continue
            # Determine if an earlier command could end the shell first
            if blocked:
                problem = blocked
                continue
            # Determine if its failure wouldn't reach the installer
            if not errexit and index != len(commands) - 1:
                problem = f"policy: 'in-target chage -d 0 {name}' isn't the last command and 'set -e' isn't in effect before it"
                continue
            found = index
            break
        # Determine if no reliable chage was found
        if found is None:
            failures.append(problem or f"policy: account '{name}' has a password but preseed/late_command has no top-level 'in-target chage -d 0 {name}'")
            continue
        before = [command for command in commands[:found] if not (command.kind == "simple" and errexit_change(command.words) is not None)]
        # Determine if a lab file's late_command runs anything else first, whose failure would leave the published password in use
        if is_lab(preseed) and name == "root" and before:
            failures.append(f"policy: 'in-target chage -d 0 {name}' must come straight after 'set -e' in preseed/late_command, or a step that fails before it would leave the published password unexpired")
        # Root's key block may lock root's password and then lift the expiry, where key_exempt finds them, and nothing else; check_lab_key runs them
        allowed = key_exempt(commands) if name == "root" else set()

        # Iterate over the commands after the chage; none may change passwords or their ageing
        for command in commands[found + 1:]:
            # Determine if the command is simple and not another account's expiry, or the key block's lock or un-expiry
            if command.kind != "simple" or chage_target(command.words) is not None or id(command) in allowed:
                continue
            # Any word naming a password command counts, so wrappers such as xargs, timeout or runuser can't hide one; /etc/passwd and the like are files
            named = [word for word in command.words if os.path.basename(word) in PASSWORD_COMMANDS and "/etc/" not in word]
            embedded = [word for word in command.words if (" " in word or "$(" in word or "`" in word) and PASSWORD_WORD.search(word)]
            # Determine if it's a password command, or runs one in an embedded script
            if named or embedded:
                failures.append(f"policy: '{shorten(command.words)}' runs after 'in-target chage -d 0 {name}' in preseed/late_command and could undo the expiry; expire passwords last")


def check_https(preseed, failures):
    """The mirror and every URL use HTTPS."""
    # Determine if the mirror protocol isn't HTTPS
    if preseed.get("mirror/protocol") != "https":
        failures.append(f"https: mirror/protocol is '{preseed.get('mirror/protocol')}', not 'https'")
    # Determine if the HTTPS mirror host is missing
    elif not preseed.get("mirror/https/hostname"):
        failures.append("https: mirror/protocol is https but mirror/https/hostname is not set")
    # Iterate over the settings; no value may use plain HTTP or FTP
    for question, (_owner, _kind, value, number) in preseed.settings.items():
        # Determine if the value has an insecure URL
        if re.search(r"\b(http|ftp)://", value):
            failures.append(f"https: {question} (line {number}) uses '{re.search(r'(http|ftp)://', value).group(0)}'")
    # Iterate over the header; the documented URLs must be HTTPS too
    for line in preseed.header:
        # Determine if the line has an insecure URL
        if re.search(r"\b(http|ftp)://", line):
            failures.append(f"https: header line uses an insecure URL: {line.strip()[:80]}")


def check_network(preseed, failures):
    """The header names no web server to boot from, and agrees with the static network and host name settings.

    The preseed is built into the ISO's initial RAM disk, so the installer
    reads it before it sets up the network, and nothing has to be repeated on
    the boot line.
    """
    # Iterate over the header; nothing may send anyone to a web server
    for line in preseed.header:
        # Determine if the line names the web server, a URL field or a boot line with a URL
        if "repositories.onezeroone.dev" in line or re.match(r"^#\s*URL\s*:", line, re.IGNORECASE) or re.search(r"(^|\s)(url|preseed/url)=", line):
            failures.append(f"network: the preseed isn't published, but its header has '{line.strip()}'")
    static = preseed.get("netcfg/disable_autoconfig") == "true"
    # Determine if the file uses static addressing
    if static:
        # Static addressing; check the values
        values = {key: preseed.get("netcfg/" + key) for key in ("get_ipaddress", "get_netmask", "get_gateway", "get_nameservers")}
        # Iterate over the values; each must be set
        for key, value in values.items():
            # Determine if the value is missing
            if not value:
                failures.append(f"network: netcfg/disable_autoconfig is true but netcfg/{key} is not set")
        # Determine if the static settings aren't confirmed
        if preseed.get("netcfg/confirm_static") != "true":
            failures.append("network: netcfg/disable_autoconfig is true but netcfg/confirm_static isn't true, so the installer would ask")
        # Try to parse the address, mask, gateway and name servers
        try:
            interface = ipaddress.ip_interface(f"{values['get_ipaddress']}/{values['get_netmask']}")
            gateway = ipaddress.ip_address(values["get_gateway"])
            # Determine if the gateway is outside the subnet
            if gateway not in interface.network:
                failures.append(f"network: gateway {gateway} is outside {interface.network}")
            # Iterate over the name servers; each must be an address
            for server in (values["get_nameservers"] or "").split():
                ipaddress.ip_address(server)
            # Success
        except (ValueError, TypeError) as error:
            # Failure; record the bad value
            failures.append(f"network: bad static address setting: {error}")
        # Iterate over the header fields that repeat the values
        for field, key in (("IP", "get_ipaddress"), ("GATEWAY", "get_gateway"), ("SUBNET MASK", "get_netmask"), ("NAMESERVER", "get_nameservers")):
            shown = preseed.header_field(field)
            # Determine if the header disagrees with the setting
            if shown is None or shown.split()[0:1] != (values[key] or "").split()[0:1]:
                failures.append(f"network: header {field} is '{shown}' but netcfg/{key} is '{values[key]}'")
    forced = preseed.get("netcfg/hostname")
    # Determine if the file forces a host name
    if forced:
        # Host name forced; netcfg/get_hostname and the header must agree
        # Determine if netcfg/get_hostname names another host
        if preseed.get("netcfg/get_hostname") not in (None, forced):
            failures.append(f"network: netcfg/get_hostname is '{preseed.get('netcfg/get_hostname')}' but netcfg/hostname forces '{forced}'")
        shown = preseed.header_field("Hostname")
        # Determine if the header shows another host name
        if shown is None or shown.split()[0:1] != [forced]:
            failures.append(f"network: header Hostname is '{shown}' but netcfg/hostname is '{forced}'")


def recipe_entries(recipe):
    """Return the entries of an expert_recipe, which each end with a lone "."."""
    entries = re.split(r"(?:^|\s)\.(?=\s|$)", recipe.split("::", 1)[-1])
    return [entry for entry in entries if entry.strip()]


def lvm_volumes_mb(recipe):
    """Return the total of the minimum sizes, in MB, of the $lvmok{ } entries in an expert_recipe."""
    total = 0
    # Iterate over the recipe's entries
    for entry in recipe_entries(recipe):
        words = entry.split()
        # Determine if it's a logical volume with a numeric minimum
        if "$lvmok{" in entry and words and words[0].isdigit():
            total += int(words[0])
    return total


def last_volume_bounded(recipe):
    """Return True if the last $lvmok{ } entry in an expert_recipe has a maximum size."""
    maximum = None
    # Iterate over the recipe's entries; keep the last volume's maximum
    for entry in recipe_entries(recipe):
        words = entry.split()
        # Determine if it's a logical volume
        if "$lvmok{" in entry and len(words) > 2:
            maximum = words[2]
    # partman reads -1, and the old 1000000000, as no maximum
    return maximum not in (None, "-1", "1000000000")


def decimal_mb(size):
    """Return a partman size such as "36 GB" in MB (10^6 bytes), or None if it isn't a number with a decimal unit."""
    match = re.match(r"^(\d+(?:\.\d+)?)\s*([kKMGT]?)B?$", size)
    # Determine if the size isn't a number with a decimal unit
    if not match:
        return None
    return float(match.group(1)) * {"": 1e-6, "k": 1e-3, "K": 1e-3, "M": 1, "G": 1e3, "T": 1e6}[match.group(2)]


def check_lvm_size(preseed, failures):
    """partman-auto-lvm/guided_size is at least the logical volumes' total, and doesn't grow the last one past its maximum.

    A smaller size makes partman-auto-lvm ask again at high priority, which an
    install at critical priority never shows, so it stops there for good. A
    size that fills the volume group (max, 100%, or none, which means all of
    it) makes the last volume with every free extent, whatever its maximum.
    """
    # Determine if the file doesn't partition with LVM
    if preseed.get("partman-auto/method") != "lvm":
        return
    size = (preseed.get("partman-auto-lvm/guided_size") or "").strip()
    percent = re.match(r"^(\d+)\s*%$", size)
    # Determine if the size fills the volume group
    if not size or size == "max" or (percent and int(percent.group(1)) >= 100):
        # Determine if the last volume is meant to have a maximum
        if last_volume_bounded(preseed.get("partman-auto/expert_recipe", "")):
            failures.append(f"lvm: partman-auto-lvm/guided_size is '{size}', so the last logical volume takes all the free space, whatever its maximum; use a size such as 36 GB")
        return
    # Determine if the size is a smaller percentage, which the checks can't work out
    if percent:
        return
    guided = decimal_mb(size)
    # Determine if the size isn't a number with a decimal unit
    if guided is None:
        failures.append(f"lvm: partman-auto-lvm/guided_size is '{size}', which the checks can't read; use max, N% or a number with kB, MB, GB or TB")
        return
    needed = lvm_volumes_mb(preseed.get("partman-auto/expert_recipe", ""))
    # Determine if the volumes don't fit in the size
    if guided < needed:
        failures.append(f"lvm: partman-auto-lvm/guided_size is {size} but the recipe's logical volumes need {needed} MB, so the installer would stop at a question it never shows")


def minimum_disk(preseed):
    """Return the match for the header's OS disk, "SCSI LUN 0, at least N GiB" (group 2 is N), or None."""
    return re.match(r"^(SCSI LUN 0),\s+at least\s+(\d+)\s+GiB\b", preseed.header_field("OS disk") or "")


def check_layout_fits(preseed, failures):
    """The recipe's minimum sizes fit the header's minimum disk, and guided_size fits the volume group on it.

    The header counts in GiB (2^30 bytes); the recipe and guided_size count in
    MB and GB (10^6 and 10^9 bytes). An entry starts with its minimum,
    priority and maximum: only the minimum has to fit, because partman grows
    an entry only into free space, and only if its priority is more than its
    minimum. If the minimums don't fit, partman skips the recipe and uses one
    of its own. If guided_size doesn't fit, the installer stops for good, as
    it does for a small one (see check_lvm_size).
    """
    header = minimum_disk(preseed)
    method = preseed.get("partman-auto/method")
    # Determine if check_disk reports the file anyway, because there's no minimum disk or no automatic partitioning
    if not header or not method:
        return
    usable = int(int(header.group(2)) * 2 ** 30 / 1e6) - LAYOUT_OVERHEAD_MB
    total = 0
    volumes = 0
    outside = 0
    # Iterate over the recipe's entries; add up the minimums, and the most the partitions outside LVM may grow to
    for entry in recipe_entries(preseed.get("partman-auto/expert_recipe", "")):
        words = entry.split()
        # Determine if a size isn't a plain number, such as swap sized as a percentage of the RAM
        if len(words) < 3 or not all(re.match(r"^\d+$", word) for word in words[:2]) or not re.match(r"^(\d+|-1)$", words[2]):
            failures.append(f"disk: the recipe entry '{shorten(words)}' has a size the checks can't read; use a number of MB")
            return
        minimum, priority, maximum = (int(word) for word in words[:3])
        total += minimum
        # Determine if it's a logical volume, or a partition that may grow
        if "$lvmok{" in entry:
            volumes += minimum
        elif priority > minimum:
            # partman reads -1, and the old 1000000000, as no maximum
            outside += max(minimum, maximum) if maximum not in (-1, 1000000000) else float("inf")
        else:
            outside += minimum
    # Determine if the minimums don't fit the disk
    if total > usable:
        failures.append(f"disk: the recipe's minimum sizes total {total} MB but the header's {header.group(2)} GiB disk has room for {usable} MB, so the installer would use a recipe of its own")
        return
    # Determine if the file doesn't partition with LVM
    if method != "lvm":
        return
    # The volume group gets what the other partitions leave, and never less than its volumes' minimums
    group = max(volumes, usable - outside)
    size = (preseed.get("partman-auto-lvm/guided_size") or "").strip()
    percent = re.match(r"^(\d+)\s*%$", size)
    guided = group * int(percent.group(1)) / 100 if percent else decimal_mb(size)
    # Determine if the size is the whole volume group, or one that check_lvm_size reports
    if guided is None:
        return
    # Determine if the size doesn't fit the volume group
    if guided > group:
        failures.append(f"lvm: partman-auto-lvm/guided_size is {size} but the volume group may have only {group} MB on the header's {header.group(2)} GiB disk, so the installer would stop at a question it never shows")
    # Determine if the size is a percentage too small for the volumes; check_lvm_size reports the other sizes
    if percent and guided < volumes:
        failures.append(f"lvm: partman-auto-lvm/guided_size is {size}, which is {guided:.0f} MB on the header's {header.group(2)} GiB disk, but the recipe's logical volumes need {volumes} MB, so the installer would stop at a question it never shows")


def check_disk(preseed, failures):
    """A guard names the OS disk for partitioning and the boot loader, and protects the others; nothing else names a disk."""
    # Determine if the file is a lab file
    if is_lab(preseed):
        unknown = sorted(question for question in preseed.settings if question.startswith("partman") and question not in UNDONE and question not in HARMLESS_PARTMAN)
        # Determine if it has a partman answer nobody has looked at
        if unknown:
            failures.append(f"disk: {', '.join(unknown)} may let partitioning run unasked after a refused install; have the guard take it back and add it to UNDONE, or to HARMLESS_PARTMAN, in Tests/Linux/Debian/pscheck.py")
        # Determine if it has an early_command, which could replace the guard or change what it stands on
        if preseed.get("preseed/early_command") is not None:
            failures.append("disk: a lab file must have no preseed/early_command, which could replace the guard in partman/early_command where the checks can't see it")
    # Determine if no automatic partitioning is set up
    if not preseed.get("partman-auto/method"):
        failures.append("disk: partman-auto/method is not set, so the checks can't confirm which disk is partitioned")
        return
    # Iterate over the settings that name a disk; a disk's name differs from one start to the next, so only the guard may set them
    for question in DISK_QUESTIONS:
        if preseed.get(question) is not None:
            failures.append(f"disk: {question} is '{preseed.get(question)}', expected no such setting; a disk's name differs from one start to the next, so only the guard may set it")
    # Iterate over the command settings besides the guard, whose choice is tested below; none may change the target disk at run time
    for question in COMMAND_SETTINGS:
        # Determine if it's the guard
        if question == "partman/early_command":
            continue
        text = preseed.get(question, "")
        # Determine if the setting runs debconf-set or debconf-set-selections and names a disk setting, in any form or quoting
        if re.search(r"debconf-set", text) and re.search(r"partman-auto/disk|grub-installer/bootdev", text):
            failures.append(f"disk: {question} runs debconf-set or debconf-set-selections and names partman-auto/disk or grub-installer/bootdev, so it may change the target disk where the checks can't see it")
    match = minimum_disk(preseed)
    # Determine if the header doesn't give the disk and its minimum size
    if not match:
        failures.append(f"disk: header 'OS disk' is '{preseed.header_field('OS disk') or ''}', expected 'SCSI LUN 0, at least N GiB'")
        return
    guard = preseed.get("partman/early_command", "")
    # Determine if there's no guard that finds the disk by its SCSI address
    if "/sys/bus/scsi/devices" not in guard:
        failures.append("disk: partman/early_command doesn't look in /sys/bus/scsi/devices for the OS disk, so nothing stops the install on the wrong disk")
        return
    problems = guard_command_problems(guard)
    # Determine if the guard runs commands by path, or ones worked out at run time
    if problems:
        # Iterate over the problems; don't run a guard that could reach past the test's PATH
        for problem in problems:
            failures.append(f"disk: the guard in partman/early_command {problem}; it may use only sleep, logger, debconf-set, the shell's built-ins and {', '.join(GUARD_TOOLS)}, by name")
        return
    check_guard(guard, int(match.group(2)), is_lab(preseed), failures)


def guard_command_problems(guard):
    """Return the guard's commands that name a path or are worked out at run time, which the test's PATH can't contain.

    Reads every simple command, and every command inside a "$(...)" or
    backquotes, with the shell reader; skips assignments and the command,
    exec and builtin prefixes to find the command name. Also refuses what
    would let the guard reach the test machine's real /sys, because only
    literal absolute "/sys/..." paths are rewritten into the fake tree: a
    change of directory (cd, pushd, popd), "/sys" not followed by "/" (as in
    "d=/sys"), and a relative "sys/" path.
    """
    problems = []
    # Iterate over each "sys" path component; each must start a literal absolute "/sys/" path
    for match in re.finditer(r"(?<![\w-])sys(?![\w-])", guard):
        start, end = match.span()
        before = guard[start - 2] if start >= 2 else " "
        # Determine if it isn't "/sys/" after a word boundary (so not "d=/sys", "sys/", "/./sys/" or "../sys")
        if not (start >= 1 and guard[start - 1] == "/" and before in " \t\n;&|()<>\"'`=" and guard[end:end + 1] == "/"):
            problems.append("names sys other than in a literal absolute /sys/ path (for example \"d=/sys\", \"sys/\" or \"/./sys/\"), which the test can't redirect to its fake /sys")
            break
    pending = [guard]
    # Iterate over the guard and the substitutions found in it
    while pending:
        text = pending.pop(0)
        # Try to read the text; check_shell reports a guard it can't read
        try:
            commands = split_commands(text)
            # Success
        except ShellError as error:
            # Failure; report it here too, because the guard isn't run
            problems.append(f"has {error}, which the checks can't analyse")
            continue
        # Iterate over the commands
        for command in commands:
            # Iterate over the words and redirection targets; queue their substitutions
            for word in command.words + [target.text for _operator, target in command.redirects]:
                pending.extend(substitutions(word))
            index = leading_assignments(command.words)
            # Iterate over the prefixes and their options
            while index < len(command.words) and command.words[index] in ("command", "exec", "builtin"):
                index += 1
                # Iterate over the prefix's options
                while index < len(command.words) and command.words[index].startswith("-") and command.words[index] != "-v":
                    index += 1
                # Determine if it's "command -v", which only looks a name up
                if index < len(command.words) and command.words[index] == "-v":
                    index = len(command.words)
            # Determine if no command name is left
            if command.kind != "simple" or index >= len(command.words):
                continue
            word, token = command.words[index], command.tokens[index]
            # Determine if the command changes directory, which the fake /sys can't follow
            if word in ("cd", "pushd", "popd"):
                problems.append(f"changes directory with '{word}', which the test can't follow into its fake /sys")
            # ElseIf determine if the name is a path or is worked out at run time
            elif "/" in word:
                problems.append(f"runs '{word}' by its path")
            elif token.expands:
                problems.append(f"runs '{word}', a command name worked out at run time")
    return problems


@functools.lru_cache(maxsize=None)
def sandbox_prefix():
    """Return the command words that run the guard in new network, IPC and UTS namespaces, or [] if they're unavailable.

    As root: unshare, then setpriv to the user nobody. Otherwise: unshare
    with a new user namespace. Each form is tried once with "true" first,
    so a machine without them falls back to the plain run.
    """
    unshare = shutil.which("unshare", path="/usr/bin:/bin:/usr/sbin:/sbin")
    setpriv = shutil.which("setpriv", path="/usr/bin:/bin:/usr/sbin:/sbin")
    # Determine if unshare is missing
    if not unshare:
        return []
    # Determine if the checks run as root
    if os.geteuid() == 0:
        # Determine if setpriv is missing; the plain run drops to nobody itself
        if not setpriv:
            return []
        import pwd  # pylint: disable=import-outside-toplevel
        nobody = pwd.getpwnam("nobody")
        prefix = [unshare, "--net", "--ipc", "--uts", "--", setpriv, f"--reuid={nobody.pw_uid}",
                  f"--regid={nobody.pw_gid}", "--clear-groups", "--no-new-privs"]
    else:
        prefix = [unshare, "--user", "--net", "--ipc", "--uts", "--"]
    # Try the prefix once
    try:
        works = subprocess.run(prefix + ["/bin/sh", "-c", "exit 0"], stdin=subprocess.DEVNULL,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=GUARD_TIMEOUT, check=False).returncode == 0
        # Success
    except (OSError, subprocess.TimeoutExpired):
        # Failure; namespaces aren't available
        works = False
    return prefix if works else []


def sandboxed(text, work, environment, errors):
    """Run a script's text under /bin/sh in the sandbox (see run_guard); return its exit code, or None if it timed out.

    work is a temporary folder the caller has filled; its "state" folder is
    given to the user nobody when the checks run as root. The script's
    output is thrown away, and its errors go to the file errors.
    """
    state = os.path.join(work, "state")
    options = {}
    prefix = sandbox_prefix()
    # Determine if the checks run as root; drop to nobody (setpriv does it when the prefix is used)
    if os.geteuid() == 0:
        import pwd  # pylint: disable=import-outside-toplevel
        nobody = pwd.getpwnam("nobody")
        os.chmod(work, 0o755)
        # Iterate over the state folder and everything in it; give each to nobody
        for folder, _folders, files in os.walk(state):
            # Iterate over the folder and its files
            for path in [folder] + [os.path.join(folder, file) for file in files]:
                os.chown(path, nobody.pw_uid, nobody.pw_gid)
        # Determine if there's no prefix to drop privileges
        if not prefix:
            options = {"user": nobody.pw_uid, "group": nobody.pw_gid, "extra_groups": []}
    with open(errors, "w", encoding="utf-8") as handle:
        process = subprocess.Popen(prefix + ["/bin/sh", "-c", text], env=environment, cwd=state,
                                   stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=handle,
                                   start_new_session=True, **options)
    # Try to wait for the script
    try:
        code = process.wait(timeout=GUARD_TIMEOUT)
        # Success
    except subprocess.TimeoutExpired:
        # Failure; the script is still running
        code = None
    # Try to kill anything the script left running in its session
    try:
        os.killpg(process.pid, signal.SIGKILL)
        # Success
    except (ProcessLookupError, PermissionError):
        # Failure; nothing was left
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
        path = shutil.which(tool, path="/usr/bin:/bin")
        # Determine if the tool exists on this machine
        if path:
            os.symlink(path, os.path.join(bin_dir, tool))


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


def machine_disks(disks, minimum):
    """Return a DISK_CASES entry's disks with their sizes in sectors (0 and -1 are the minimum and one less)."""
    return [(address, name, minimum + size if size in (0, -1) else size) for address, name, size in disks]


def run_guard(guard, machine, sleep_fails=False, set_fails=False, udevadm=0, logger_fails=False):
    """Run the guard on a fake machine; return (exit code, or None if it timed out; whether it waited for good; what it showed on console 9; commands not found; the answers it set; what it logged with logger, one line per call).

    machine is a dictionary: disks (each one's SCSI address, name and size in
    sectors), vendor and product (the SMBIOS strings; None for none),
    cmdline (the boot line) and keys (the ISO's key file; None for none).
    Literal absolute /sys/ paths, /proc/cmdline, /dev/tty9 and KEY_FILE are
    rewritten to fakes in a temporary folder; guard_command_problems refuses
    any other way of reaching /sys (cd, a bare "/sys", a relative "sys/")
    before the guard runs, so the result doesn't depend on the test machine.
    Limit: only plain forms are recognised; a path built with quotes
    (/s'y's/), a backslash, glob characters (/s?s/, /*/block) or a command
    such as tr isn't, so such a guard could still read the real /sys. Low
    risk, because the guards are our own; review guards for such forms.

    The guard runs under /bin/sh with an empty environment except a PATH of
    stubs (sleep, logger, debconf-set) and links to GUARD_TOOLS, in a new session that is
    killed after GUARD_TIMEOUT seconds. When the checks run as root, it runs
    as the user nobody instead. Where unshare works, it also runs in new
    network, IPC and UTS namespaces, so it has no network. Commands the shell
    reports as "not found" are returned even if the guard hides their exit
    127 (for example with "|| true"). The sleep stub, or with sleep_fails the
    tail stub, kills a guard that waits (see write_wait_stubs); with
    sleep_fails or set_fails, debconf-set fails too; if set_fails is a
    question's name, it fails only for that question. With logger_fails,
    logger records its arguments and then exits 1.
    """
    with tempfile.TemporaryDirectory() as work:
        fakes = {"sys/class/dmi/id/sys_vendor": machine["vendor"],
                 "sys/class/dmi/id/product_name": machine["product"],
                 "cmdline": machine["cmdline"]}
        # Iterate over the disks; each has a size under /sys/block and under its SCSI address, as on a real machine
        for address, name, sectors in machine["disks"]:
            fakes[f"sys/block/{name}/size"] = sectors
            fakes[f"sys/bus/scsi/devices/{address}/block/{name}/size"] = sectors
        # Iterate over the other entries a real machine has there
        for name in ("host0", "target0:0:0"):
            fakes[f"sys/bus/scsi/devices/{name}/uevent"] = ""
        # Iterate over the fake files; write each one that should exist
        for path, value in fakes.items():
            # Determine if the file should exist
            if value is not None:
                path = os.path.join(work, path)
                os.makedirs(os.path.dirname(path), exist_ok=True)
                with open(path, "w", encoding="ascii") as handle:
                    handle.write(f"{value}\n")
        keys = os.path.join(work, "keys")
        # Determine if the ISO holds a key file
        if machine["keys"] is not None:
            with open(keys, "w", encoding="ascii") as handle:
                handle.write(machine["keys"])
        bin_dir = os.path.join(work, "bin")
        state = os.path.join(work, "state")
        os.makedirs(bin_dir)
        os.makedirs(state)
        answers_file = os.path.join(state, "answers")
        logged_file = os.path.join(state, "logged")
        console = os.path.join(state, "tty9")
        write_wait_stubs(bin_dir, state, sleep_fails)
        # Stub debconf-set: record the answer; fail for every question, for none, or for the one named
        fails = f"test \"$1\" != '{set_fails}' || exit 1\nexit 0" if isinstance(set_fails, str) else f"exit {int(sleep_fails or set_fails)}"
        write_stub(os.path.join(bin_dir, "debconf-set"), f"#!/bin/sh\nprintf '%s=%s\\n' \"$1\" \"$2\" >> '{answers_file}'\n{fails}\n")
        # Stub logger: record its arguments, one line per call
        write_stub(os.path.join(bin_dir, "logger"), f"#!/bin/sh\necho \"$*\" >> '{logged_file}'\nexit {int(logger_fails)}\n")
        # Determine if there's a udevadm; stub it, as there are no devices to wait for
        if udevadm is not None:
            write_stub(os.path.join(bin_dir, "udevadm"), f"#!/bin/sh\nexit {udevadm}\n")
        link_tools([tool for tool in GUARD_TOOLS if not os.path.exists(os.path.join(bin_dir, tool))], bin_dir)
        command = guard
        # Iterate over the paths the guard uses; point each at its fake
        for path, fake in ((r"/sys(?=/)", os.path.join(work, "sys")), (r"/proc/cmdline\b", os.path.join(work, "cmdline")),
                           (r"/dev/tty9\b", console), (re.escape(KEY_FILE) + r"\b", keys)):
            command = re.sub(r"(?<![\w./-])" + path, lambda _match, fake=fake: fake, command)
        environment = {"PATH": bin_dir, "HOME": state, "LC_ALL": "C"}
        errors = os.path.join(work, "stderr")
        code = sandboxed(command, work, environment, errors)
        with open(errors, encoding="utf-8", errors="replace") as handle:
            # The shell (dash) reports "/bin/sh: 1: <name>: not found"
            missing = sorted(set(re.findall(r"^\S*sh: (?:\d+: )?(.+?): not found$", handle.read(), re.MULTILINE)))
        shown = ""
        # Determine if the guard wrote to console 9
        if os.path.exists(console):
            with open(console, encoding="utf-8", errors="replace") as handle:
                shown = handle.read()
        answers = {}
        # Determine if the guard set any answers
        if os.path.exists(answers_file):
            with open(answers_file, encoding="utf-8", errors="replace") as handle:
                answers = dict(line.rstrip("\n").split("=", 1) for line in handle)
        logged = ""
        # Determine if the guard logged anything
        if os.path.exists(logged_file):
            with open(logged_file, encoding="utf-8", errors="replace") as handle:
                logged = handle.read()
        return code, code == -signal.SIGKILL and os.path.exists(os.path.join(state, "waited")), shown, missing, answers, logged


def ends_settle_early(word):
    """Return True for a udevadm settle option that can end the wait before the disks are set up: -E, or --exit-if-exists or an abbreviation of it."""
    name = word.split("=", 1)[0]
    return word.startswith("-E") or (len(name) > 2 and "--exit-if-exists".startswith(name))


def is_settle(command):
    """Return True for a simple command that runs "udevadm settle --timeout=N", N > 0, and that the guard always waits for.

    The command must be at the top level (in no if, loop, { } or subshell), in the foreground (not sent
    to the background with &), with no &&, || or | before it, and without -E or --exit-if-exists,
    which can end the wait early.
    """
    words = command.words
    timeouts = [word[len("--timeout="):] for word in words[2:] if word.startswith("--timeout=")]
    return (command.kind == "simple" and words[:2] == ["udevadm", "settle"] and command.depth == 0
            and command.before not in ("&&", "||", "|") and command.after != "&"
            and not any(ends_settle_early(word) for word in words[2:])
            and len(timeouts) == 1 and timeouts[0].isdigit() and int(timeouts[0]) > 0)


def check_guard(guard, gib, lab, failures):
    """The guard chooses the one disk at SCSI LUN 0, whatever its name, and stops if there's none, more than one, or too small a one.

    A lab file's guard must also stop on a computer that isn't a Hyper-V VM
    and for a missing SSH public key, and show a plain message when it stops.
    """
    minimum = gib * 1024 * 1024 * 2
    try:
        commands = split_commands(guard)
    except ShellError:
        commands = []
    listing = [n for n, c in enumerate(commands) if [w for w in c.words if "/sys/bus/scsi/devices" in w]]
    settles = [n for n, c in enumerate(commands) if is_settle(c)]
    # Determine if a lab guard lists the disks before udev has set up those found so far (PaulBlart's L1)
    if lab and (not settles or not listing or settles[0] > listing[0]):
        failures.append("disk: the disk guard must run 'udevadm settle' before it lists the disks: at the top level, in the "
                        "foreground, with a --timeout= above 0, without -E or --exit-if-exists, and with no && or || before it; "
                        "otherwise a second disk at LUN 0 detected late could be chosen instead of refused")
    good = {"disks": machine_disks((("0:0:0:0", "sda", 0),), minimum), "vendor": HYPERV[0], "product": HYPERV[1],
            "cmdline": "BOOT_IMAGE=/install.amd/vmlinuz priority=critical vga=788 --- quiet", "keys": None}
    keyed = "BOOT_IMAGE=/install.amd/vmlinuz priority=critical vga=788 ozo.rootkey=1 --- quiet"
    # The reason line each of a lab file's refusals must show, by kind
    reasons = {"computer": "This computer isn't a Hyper-V virtual machine.",
               "disk": f"The first disk (SCSI LUN 0) is missing or smaller than {gib} GiB.",
               "many": "More than one disk is a first disk (SCSI LUN 0).",
               "missing": "This ISO should hold an SSH public key, but it's missing."}
    # Build the cases: (description, what differs from a good machine, the kind of refusal, or None if it should pass)
    cases = [(text, {"disks": machine_disks(disks, minimum)}, refusal) for text, disks, refusal, _disk in DISK_CASES]
    # Determine if the file is a lab file
    if lab:
        qemu = {"vendor": "QEMU", "product": "Standard PC (Q35 + ICH9, 2009)"}
        cases += [
            ("a QEMU computer", qemu, "computer"),
            ("a QEMU computer with ozo.guard=any-vm on the boot line", {**qemu, "cmdline": "ozo.guard=any-vm"}, "computer"),
            ("a Microsoft computer that isn't a virtual machine", {"product": "Surface Pro 9"}, "computer"),
            ("a product name that only starts with 'Virtual Machine'", {"product": "Virtual Machine 2"}, "computer"),
            ("another vendor's 'Virtual Machine'", {"vendor": "Example Corporation"}, "computer"),
            ("a vendor name that only starts with 'Microsoft Corporation'", {"vendor": "Microsoft Corporation Ltd"}, "computer"),
            ("a product name that only ends with 'Virtual Machine'", {"product": "Example Virtual Machine"}, "computer"),
            ("a computer with no SMBIOS strings", {"vendor": None, "product": None}, "computer"),
            ("ozo.rootkey=1 and no key file", {"cmdline": keyed}, "missing"),
            ("ozo.rootkey=1 and an empty key file", {"cmdline": keyed, "keys": ""}, "missing"),
            ("ozo.rootkey=1 and a key", {"cmdline": keyed, "keys": GOOD_KEY}, None),
            ("a key without ozo.rootkey=1", {"keys": GOOD_KEY}, None),
            ("ozo.rootkey=10 and no key file", {"cmdline": "ozo.rootkey=10"}, None)]
    # Iterate over the cases
    for description, changes, kind in cases:
        should_stop = kind is not None
        code, waited, shown, missing, answers, logged = run_guard(guard, {**good, **changes})
        # Determine if the shell reported a command it couldn't find, whatever the exit code
        if missing and code != 127:
            failures.append(f"disk: the guard in partman/early_command uses a command the test doesn't provide ('{', '.join(missing)}') for {description}, and hides its exit 127; it may use only sleep, logger, debconf-set, the shell's built-ins and {', '.join(GUARD_TOOLS)}")
        # Determine if the guard didn't finish
        if code is None:
            failures.append(f"disk: the guard in partman/early_command didn't finish within {GUARD_TIMEOUT} s for {description}; it must wait with sleep (which the test replaces), not a busy loop or another blocking command")
            # Every other case would wait as long
            return
        # ElseIf determine if the guard used a command the test doesn't provide
        elif code == 127:
            failures.append(f"disk: the guard in partman/early_command uses a command the test doesn't provide (exit 127) for {description}; it may use only sleep, logger, debconf-set, the shell's built-ins and {', '.join(GUARD_TOOLS)}")
        # ElseIf determine if the guard should have stopped but didn't
        elif should_stop and (code == 0 or not waited):
            failures.append(f"disk: the guard in partman/early_command doesn't stop for {description} (exit {code}, waited: {waited})")
        # ElseIf determine if the guard stopped a good machine
        elif not should_stop and (code != 0 or waited):
            failures.append(f"disk: the guard in partman/early_command stops for {description} (exit {code}, waited: {waited})")
        # Determine if a lab file's guard stopped
        if lab and should_stop and code:
            # Iterate over what it must show: what to do, and the escape sequence that brings console 9 to the front
            for text in ("Nothing was written", "Turn this computer off", "\x1b[12;9]"):
                # Determine if it didn't show it
                if text not in shown:
                    failures.append(f"disk: the guard in partman/early_command doesn't show {text!r} on console 9 for {description}")
            given = [found for found, reason in reasons.items() if reason in shown]
            # Determine if it gives the wrong reason, none, or more than one
            if given != [kind]:
                failures.append(f"disk: the guard in partman/early_command must show the reason {reasons[kind]!r} for {description}, but shows {' and '.join(repr(reasons[found]) for found in given) or 'no known reason'}")
            # Determine if it offers to try again for anything but the disk, or not for the disk
            if ("or try again" in shown) != (kind == "disk"):
                failures.append(f"disk: the guard in partman/early_command must say 'or try again' for a wrong disk and nothing else, but gets it wrong for {description}")
        # Determine if a lab file's guard waited
        if lab and should_stop and waited:
            wrong = [question for question, value in UNDONE.items() if answers.get(question) != value]
            # Determine if it left an answer that lets partitioning run unasked
            if wrong:
                failures.append(f"disk: the guard in partman/early_command doesn't take back {', '.join(wrong)} with debconf-set before it waits for {description}")
        # Determine if the guard showed something without stopping
        if not should_stop and shown:
            failures.append(f"disk: the guard in partman/early_command shows a message for {description}, which it lets through")
        disk = dict((text, f"/dev/{name}") for text, _disks, _refusal, name in DISK_CASES).get(description, "/dev/sda")
        # Iterate over the settings that name a disk
        for question in DISK_QUESTIONS:
            chosen = answers.pop(question, None)
            # Determine if the guard chose a disk on a machine it refuses, or the wrong one on a good machine
            if should_stop and chosen is not None:
                failures.append(f"disk: the guard in partman/early_command sets {question} to '{chosen}' for {description}, which it must refuse")
            elif not should_stop and code == 0 and chosen != disk:
                failures.append(f"disk: the guard in partman/early_command sets {question} to '{chosen}' for {description}, expected '{disk}'")
        # Determine if the guard changed another answer without stopping
        if not should_stop and answers:
            failures.append(f"disk: the guard in partman/early_command changes {', '.join(answers)} for {description}, which it lets through")
        chosen_lines = [line for line in logged.splitlines() if CHOSEN_LOG in line]
        # Determine if a lab file's guard didn't log the disk it chose, so the install's logs wouldn't name it
        if lab and not should_stop and code == 0 and f"{CHOSEN_LOG} {disk}," not in logged:
            failures.append(f"disk: the guard in partman/early_command doesn't log '{CHOSEN_LOG} {disk}, ...' with logger for {description}, so the install's logs wouldn't name the disk it chose")
        # ElseIf determine if a lab file's guard logged the disk it chose more than once, or without the tag the docs tell readers to look for
        elif lab and not should_stop and code == 0:
            # Determine if it logged the disk more than once
            if len(chosen_lines) != 1:
                failures.append(f"disk: the guard in partman/early_command logs '{CHOSEN_LOG} ...' {len(chosen_lines)} times for {description}, expected once")
            # Determine if it logged the disk without the tag ozo-guard
            if not all(re.match(r"^(?:-\S+ )*-t ozo-guard ", line) for line in chosen_lines):
                failures.append(f"disk: the guard in partman/early_command logs '{CHOSEN_LOG} ...' without 'logger -t ozo-guard' for {description}, so a search for the tag wouldn't find it")
        # Determine if a lab file's guard logged a chosen disk on a machine it refuses
        if lab and should_stop and CHOSEN_LOG in logged:
            failures.append(f"disk: the guard in partman/early_command logs '{CHOSEN_LOG} ...' for {description}, which it must refuse")
    # Determine if the file is a lab file
    if lab:
        # Run the guard on a good machine whose installer can't be told which disk to use
        code, waited, shown, _missing, _answers, logged = run_guard(guard, good, set_fails=True)
        # Determine if the guard let it through, or didn't say why
        if not waited or "The installer couldn't be told which disk to use." not in shown:
            failures.append(f"disk: the guard in partman/early_command must stop, and say why, if debconf-set fails (exit {code})")
        # Determine if the guard logged a chosen disk that the installer couldn't be told about
        if CHOSEN_LOG in logged:
            failures.append(f"disk: the guard in partman/early_command logs '{CHOSEN_LOG} ...' although debconf-set failed")
        # Run it again where only the last disk setting fails: the installer still doesn't know the whole answer
        code, waited, _shown, _missing, _answers, logged = run_guard(guard, good, set_fails=DISK_QUESTIONS[-1])
        # Determine if the guard let it through, or logged a chosen disk all the same
        if not waited or CHOSEN_LOG in logged:
            failures.append(f"disk: the guard in partman/early_command must stop, and log no chosen disk, if only the debconf-set of {DISK_QUESTIONS[-1]} fails (exit {code}, waited: {waited}, logged: {CHOSEN_LOG in logged})")
        # Run it on a good machine whose logger fails: the log line must never stop an install
        code, waited, shown, _missing, answers, _logged = run_guard(guard, good, logger_fails=True)
        chosen = [answers.get(question) for question in DISK_QUESTIONS]
        # Determine if the guard didn't let it through quietly to /dev/sda
        if code != 0 or waited or shown or chosen != ["/dev/sda"] * len(DISK_QUESTIONS):
            failures.append(f"disk: the guard in partman/early_command must let a good machine through quietly to /dev/sda when logger fails, but exits {code}, sets {', '.join(DISK_QUESTIONS)} to {chosen}{' and shows a message' if shown else ''}; end the log line with '|| :'")
        # Iterate over a udevadm that fails and none at all (D24): the guard must behave as before
        for description, udevadm in (("a udevadm that fails", 1), ("no udevadm", None)):
            code, waited, shown, missing, answers, _logged = run_guard(guard, good, udevadm=udevadm)
            chosen = [answers.get(question) for question in DISK_QUESTIONS]
            # Determine if the guard didn't let a good machine through quietly to /dev/sda, or used another missing command
            if code != 0 or waited or shown or chosen != ["/dev/sda"] * len(DISK_QUESTIONS) or [name for name in missing if name != "udevadm"]:
                failures.append(f"disk: the guard in partman/early_command must ignore {description} and let a good machine through quietly to /dev/sda, but exits {code}, sets {', '.join(DISK_QUESTIONS)} to {chosen}{' and shows a message' if shown else ''}")
        # Run the guard once more, on a machine it refuses, with a sleep and a debconf-set that fail
        code, waited, _shown, _missing, _answers, _logged = run_guard(guard, {**good, "disks": []}, sleep_fails=True)
        # Determine if the guard stopped waiting, or went round its loop without stopping
        if not waited:
            failures.append(f"disk: the guard in partman/early_command doesn't keep waiting, quietly, when sleep and debconf-set fail (exit {code}); use 'while :; do sleep 3600 || tail -f /dev/null; done'")


def shadow_state(target):
    """Return (locked, expired) for root in a fake installed system's shadow file; expired if it can't tell.

    The same rule as the kickstart library's: locked if the password field
    holds only "!" or "*", no hash (a hash kept behind a "!", as usermod -L
    leaves it, counts as not locked, because an unlock brings the published
    password back); expired, as pam_unix sees it with no maximum age, if
    the last change is day 0. An empty last change is not expired. A date
    is turned into its day; the date stub's clock reads 1970-01-01, as an
    installer's unset clock would. Anything unreadable counts as the
    published password in use.
    """
    try:
        with open(os.path.join(target, "etc", "shadow"), encoding="ascii") as handle:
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
    return f"{'locked' if state[0] else 'not locked'} and {'expired' if state[1] else 'not expired'}"


def run_key_block(block, keys, existing, fail=None):
    """Run late_command's key block on a fake installed system; return (exit code, authorized_keys or None, its mode, the folder's mode, its log or None, (locked, expired)).

    keys is the ISO's key file and existing is root's authorized_keys
    before the block runs; None for none, or FOLDER to make it a folder,
    which can't be written. fail names a command that fails in the
    installed system (usermod or chage), or is APPEND for a cat that
    appends only the first line of the ISO's key file and exits 0 (so only
    the check that authorized_keys ends with the keys can stop the block).
    Root's password starts expired, as late_command leaves it. Sandboxed as in run_guard. As in the installer,
    ssh-keygen, usermod and chage aren't on the PATH: only the chroot stub
    finds them, and only for the fake /target.
    """
    with tempfile.TemporaryDirectory() as work:
        bin_dir = os.path.join(work, "bin")
        target = os.path.join(work, "state", "target")
        root = os.path.join(target, "root")
        folder = os.path.join(root, ".ssh")
        path = os.path.join(folder, "authorized_keys")
        os.makedirs(bin_dir)
        os.makedirs(root)
        os.makedirs(os.path.join(target, "etc"))
        with open(os.path.join(target, "etc", "shadow"), "w", encoding="ascii") as handle:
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
        target_bin = os.path.join(work, "target-bin")
        os.makedirs(target_bin)
        write_stub(os.path.join(target_bin, "ssh-keygen"), KEYGEN_STUB)
        # Iterate over the shadow stubs; write each for this fake /target
        for name, (pattern, program) in SHADOW_STUBS.items():
            write_stub(os.path.join(target_bin, name),
                       SHADOW_STUB.format(bin=bin_dir, target=target, name=name, pattern=pattern, program=program))
        write_stub(os.path.join(bin_dir, "chroot"), f"#!/bin/sh\ntest \"$1\" = '{target}' || exit 125\nshift\nPATH='{target_bin}' exec \"$@\"\n")
        write_stub(os.path.join(bin_dir, "date"), DATE_STUB)
        # Determine if appending the keys should store only their first line
        if fail == APPEND:
            write_stub(os.path.join(bin_dir, "cat"), APPEND_STUB.format(keys=key_file, cat=shutil.which("cat", path="/usr/bin:/bin")))
        link_tools([tool for tool in GUARD_TOOLS + ("chmod", "mkdir", "mv") if not os.path.exists(os.path.join(bin_dir, tool))], bin_dir)
        command = block.replace("/target", target).replace(KEY_FILE, key_file)
        code = sandboxed("set -e; " + command, work, {"PATH": bin_dir, "LC_ALL": "C"}, os.path.join(work, "stderr"))
        logged = None
        log = os.path.join(root, "ozo-root-key.log")
        # Determine if the block left a log
        if os.path.exists(log):
            with open(log, encoding="utf-8", errors="replace") as handle:
                logged = handle.read()
        password = shadow_state(target)
        # Determine if there's no authorized_keys file
        if not os.path.isfile(path):
            return code, None, None, None, logged, password
        with open(path, encoding="ascii", errors="replace") as handle:
            return code, handle.read(), os.stat(path).st_mode & 0o777, os.stat(folder).st_mode & 0o777, logged, password


def logs_keys(logged, keys):
    """Return whether a log holds the fingerprint (as the ssh-keygen stub prints it) of each of the keys and nothing else's, or "none" if there are no keys."""
    wanted = ["SHA256:" + line.split()[1] for line in (keys or "").splitlines()]
    return re.findall(r"SHA256:\S+", logged) == wanted and ("none" in logged) == (not wanted)


def check_lab_key(preseed, failures):
    """late_command, under a top-level "set -e" and once root's password is expired, adds the ISO's SSH public keys, if any, to root's authorized_keys (lab VM)."""
    # Determine if the file is something else
    if not is_lab(preseed):
        return
    # Determine if the file itself holds a public key; the repository is public
    if PUBLIC_KEY.search("\n".join(preseed.raw)):
        failures.append("key: the file holds an SSH public key; keys belong on the ISO, never in this public repository")
    commands = preseed.commands("preseed/late_command")
    # Determine if late_command can't be read; check_shell reports it
    if commands is None:
        return
    match = re.search(r"(?<=; )if test -s " + re.escape(KEY_FILE) + r"; then .*?; fi(?=;|$)", preseed.get("preseed/late_command", ""))
    # Determine if there's no key block
    if not match:
        failures.append(f"key: preseed/late_command has no 'if test -s {KEY_FILE}; then ...; fi'")
        return
    errexit = False
    expired = False
    # Iterate over the commands, up to the key block; find out if "set -e" is in effect and root's password expired there
    for command in commands:
        # Determine if the command is the key block
        if command.kind == "if" and command.children and command.children[0].words == ["test", "-s", KEY_FILE]:
            # Determine if a failure in it could go unnoticed
            if command.depth or command.before not in ("start", ";") or command.after not in (";", "end") or not errexit:
                failures.append("key: the key block in preseed/late_command must be a top-level command after 'set -e', or a damaged key wouldn't stop the install")
            # Determine if a failure in it could leave the published password in use
            if not expired:
                failures.append("key: the key block in preseed/late_command must come after 'in-target chage -d 0 root', or a damaged key would leave root's published password unexpired")
            break
        # Determine if the command expires root's password
        if command.kind == "simple" and command.depth == 0 and chage_target(command.words) == "root":
            expired = True
        change = errexit_change(command.words) if command.kind == "simple" else None
        # Determine if the command turns errexit off (at any depth) or on (at the top level)
        if change is False or (change and command.depth == 0):
            errexit = change
    problems = guard_command_problems(match.group(0))
    # Determine if the block runs commands by path, or ones worked out at run time
    if problems:
        failures.extend(f"key: the key block in preseed/late_command {problem}" for problem in problems)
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
            ("a good key and a damaged one", GOOD_KEY + BAD_KEY, None, None, True, None, EXPIRED),
            ("a damaged key with no newline", JUNK, None, None, True, None, EXPIRED),
            ("a good key and a damaged one with no newline", GOOD_KEY + JUNK, None, None, True, None, EXPIRED),
            ("a good key with no newline", GOOD_KEY.rstrip("\n"), None, GOOD_KEY.rstrip("\n"), False, None, LOCKED),
            ("an empty key file", "", None, None, False, None, EXPIRED),
            ("an authorized_keys that can't be written", GOOD_KEY, FOLDER, None, True, None, EXPIRED),
            ("a lock that fails", GOOD_KEY, None, GOOD_KEY, True, "usermod", EXPIRED),
            ("a change of the expiry that fails", GOOD_KEY, None, GOOD_KEY, True, "chage", (True, True)),
            ("two keys appended as only the first", GOOD_KEY + OTHER_KEY, None, GOOD_KEY, True, APPEND, EXPIRED)):

        code, found, mode, folder_mode, logged, state = run_key_block(match.group(0), keys, before, fail)
        # Determine if root's password is left in another state; a usable published password is the worst
        if state != password:
            failures.append(f"key: with {description}, root's password is {password_words(state)}, expected {password_words(password)}")
        # Determine if the block failed or passed wrongly
        if (code != 0) != should_fail:
            failures.append(f"key: with {description}, the key block in preseed/late_command exits {code}")
        # ElseIf determine if authorized_keys is wrong
        elif found != after:
            failures.append(f"key: with {description}, root's authorized_keys is {found!r}, expected {after!r}")
        # ElseIf determine if its permissions, or a new folder's, are wrong
        elif found is not None and (mode != 0o600 or (before is None and folder_mode != 0o700)):
            failures.append(f"key: with {description}, authorized_keys is {mode:o} and its folder {folder_mode:o}, expected 600 and 700")
        # ElseIf determine if it doesn't log each key's fingerprint, or that there's none
        elif not should_fail and not logs_keys(logged or "", keys):
            failures.append(f"key: with {description}, /target/root/ozo-root-key.log holds {logged!r}, expected each key's fingerprint, or 'none' for no key")


def echo_writes(commands):
    """Return ({path: [lines]}, {(command index, redirection index)}) for the files written with echo.

    Understands, at the top level and after ";" or at the start only,
    "echo 'text' > path" (or >>) and a group of plain echo commands,
    "{ echo 'a'; echo 'b'; } > path". An echo with an option, a backslash
    or an expansion isn't read. The second value lists the redirections it
    read, so other writes can be told apart.
    """
    files = {}
    used = set()
    # plain function; return the text of an "echo <text>" with no redirection, or None
    def plain(command):
        # Determine if the command is exactly echo and one fixed argument
        if command.kind == "simple" and len(command.words) == 2 and command.words[0] == "echo" and not command.tokens[0].quoted \
                and not command.redirects and not command.tokens[1].expands and "\\" not in command.words[1] and not command.words[1].startswith("-"):
            return command.words[1]
        return None
    # Iterate over the commands; keep the top-level echo writes
    for index, command in enumerate(commands):
        # Determine if the command isn't a top-level, unconditional command with one redirection
        if command.depth != 0 or command.before not in ("start", ";") or len(command.redirects) != 1:
            continue
        operator, target = command.redirects[0]
        # Determine if the redirection isn't a plain write
        if operator not in (">", ">>") or target.expands:
            continue
        # Determine what kind of command writes
        if command.kind == "simple":
            echo = Command("simple", "", 0)
            echo.words, echo.tokens = command.words, command.tokens
            lines = [plain(echo)]
        elif command.kind == "{" and command.children:
            lines = [plain(child) for child in command.children]
        else:
            continue
        # Determine if any line isn't a plain echo
        if None in lines:
            continue
        # Determine if the redirection truncates the file
        path = normalise(target.text)
        if operator == ">":
            files[path] = []
        files.setdefault(path, []).extend(lines)
        used.add((index, 0))
    return files, used


def touch_allowed(base, arguments, written):
    """Return True if the command is one that may touch SSH or APT configuration: mkdir -p of sshd_config.d, or a safe chmod of a file the echo writes created."""
    arguments = [normalise(argument) for argument in arguments]
    # Determine if it's mkdir -p of the drop-in folder
    if base == "mkdir" and any(not argument.startswith("-") for argument in arguments) \
            and all(argument in ("-p", "/target/etc/ssh/sshd_config.d") for argument in arguments):
        return True
    # Determine if it's a chmod, not group- or world-writable, of a file the echo writes created
    if base == "chmod" and len(arguments) == 2 and re.match(r"^0?[0-7]{3}$", arguments[0]) \
            and int(arguments[0], 8) & 0o022 == 0 and arguments[1] in written:
        return True
    return False


def check_config_writes(preseed, failures):
    """Nothing touches SSH or APT configuration except the echo writes the checks read."""
    # Iterate over the command settings
    for question in COMMAND_SETTINGS:
        commands = preseed.commands(question)
        # Determine if the setting is absent or can't be read; check_shell reports the latter
        if not commands:
            continue
        written, used = echo_writes(commands) if question == "preseed/late_command" else ({}, set())
        # Iterate over the commands
        for index, command in enumerate(commands):
            # Iterate over the redirections
            for number, (operator, target) in enumerate(command.redirects):
                # Determine if the redirection writes protected configuration in a form that isn't read
                path = normalise(target.text)
                if PROTECTED.search(path) and not ((index, number) in used and (SSH_DROPIN.match(path) or APT_FILE.match(path))):
                    failures.append(f"config: {question} writes {target.text} with '{operator}' in a form the checks don't read; only a top-level echo, or a {{ echo ...; }} group, may write an sshd_config.d/*.conf drop-in or an apt.conf.d file, and nothing may write /etc/apt/apt.conf")
            # Determine if the command is compound
            if command.kind != "simple":
                continue
            hits = [word for word in command.words if PROTECTED.search(normalise(word))]
            # Determine if the command names protected configuration
            if not hits:
                continue
            base, arguments = command_name(command.words)
            # Determine if the command isn't one that may touch it
            if not touch_allowed(base, arguments, written):
                failures.append(f"config: {question} runs '{shorten(command.words)}' on {hits[0]}; only the echo writes the checks read, 'mkdir -p' of sshd_config.d, and a chmod (not group- or world-writable) of a file those writes made may touch SSH or APT configuration")


def check_ssh(preseed, failures):
    """SSH accepts keys only and root by key only."""
    tasks = preseed.get("tasksel/first", "")
    packages = preseed.get("pkgsel/include", "").split()
    installed = "ssh-server" in [task.strip() for task in tasks.split(",")] or "openssh-server" in packages
    # Iterate over the openssh-server questions and the values they need; checked whenever they're set
    for question, value in (("openssh-server/permit-root-login", "true"), ("openssh-server/password-authentication", "false")):
        # Determine if the question isn't preseeded to the safe value
        if (installed or preseed.get(question) is not None) and preseed.get(question) != value:
            failures.append(f"ssh: {question} is '{preseed.get(question)}', expected '{value}'")
    # Determine if no SSH server is installed
    if not installed:
        return
    commands = preseed.commands("preseed/late_command")
    # Determine if late_command can't be read; check_shell reports it
    if commands is None:
        return
    files, _used = echo_writes(commands)
    dropins = {path: lines for path, lines in files.items() if SSH_DROPIN.match(path)}
    # Determine if late_command writes no drop-in
    if not dropins:
        failures.append("ssh: preseed/late_command writes no /target/etc/ssh/sshd_config.d/*.conf drop-in with echo")
        return
    # Collect each keyword's first value, because sshd uses the first one it reads
    settings = {}
    # Iterate over the drop-ins in the order sshd reads them
    for path in sorted(dropins):
        # Iterate over the lines; keep the first value of each keyword
        for line in dropins[path]:
            text = line.strip()
            # Determine if the line is blank or a comment
            if not text or text.startswith("#"):
                continue
            match = re.match(r"^([^\s=]+)(?:\s*=\s*|\s+)?(.*)$", text)
            keyword = match.group(1).lower()
            keyword = SSH_ALIASES.get(keyword, keyword)
            # Determine if the line starts a Match block or includes another file
            if keyword in ("match", "include"):
                failures.append(f"ssh: {os.path.basename(path)} has '{text}'; the checks don't evaluate Match or Include, so the drop-in must not use them")
                continue
            settings.setdefault(keyword, match.group(2).strip().strip('"').lower())
    # Iterate over the settings; PermitEmptyPasswords may be left out, because sshd's default is no
    for keyword, allowed in (("PermitRootLogin", ("prohibit-password", "without-password", "no")), ("PasswordAuthentication", ("no",)), ("KbdInteractiveAuthentication", ("no",)), ("PermitEmptyPasswords", ("no", None))):
        value = settings.get(keyword.lower())
        # Determine if the setting is missing or unsafe
        if value not in allowed:
            failures.append(f"ssh: the drop-in sets {keyword} to {value!r}, expected {' or '.join(filter(None, allowed))}")


def check_updates(preseed, failures):
    """unattended-upgrades installs every update from the release daily and never reboots."""
    # Determine if unattended-upgrades isn't installed
    if preseed.get("pkgsel/update-policy") != "unattended-upgrades" and "unattended-upgrades" not in preseed.get("pkgsel/include", "").split():
        failures.append(f"updates: pkgsel/update-policy is '{preseed.get('pkgsel/update-policy')}' and pkgsel/include lacks unattended-upgrades, so nothing installs updates")
    # Determine if the package's own switch is turned off
    if preseed.get("unattended-upgrades/enable_auto_updates") == "false":
        failures.append("updates: unattended-upgrades/enable_auto_updates is false")
    # Iterate over every setting; nothing may set automatic reboots to anything but false or 0
    for question, (_owner, _kind, value, number) in preseed.settings.items():
        # Iterate over the Automatic-Reboot values in the setting
        for found in re.findall(r'automatic-reboot(?![\w-])\s*"?([^";\s]*)', value, re.IGNORECASE):
            # Determine if the value isn't clearly off
            if found.lower() not in ("false", "0"):
                failures.append(f"updates: {question} (line {number}) turns on Unattended-Upgrade::Automatic-Reboot, or doesn't clearly turn it off ('{found}')")
    # Iterate over the command settings; no command may name the update packages or units (systemctl disable or mask, apt-get purge)
    for question in COMMAND_SETTINGS:
        commands = preseed.commands(question) or []
        _files, used = echo_writes(commands)
        # Collect the echo commands whose writes the checks read; their text is checked below
        read = set()
        # Iterate over the read writes; keep the command and the echo commands in its group
        for index, _number in used:
            read.add(id(commands[index]))
            read.update(id(child) for child in commands[index].children)
        # Iterate over the other simple commands
        for command in commands:
            # Determine if the command is compound, or an echo write the checks read
            if command.kind != "simple" or id(command) in read:
                continue
            # Words that name SSH or APT configuration are left to check_config_writes
            names = [word for word in command.words if UPDATES_NAMES.search(word) and not PROTECTED.search(normalise(word))]
            # Determine if the command names an update package or unit
            if names:
                failures.append(f"updates: {question} runs '{shorten(command.words)}', which names '{names[0]}'; nothing may stop, mask, remove or change unattended-upgrades or the apt-daily units")
    commands = preseed.commands("preseed/late_command")
    # Determine if late_command can't be read; check_shell reports it
    if commands is None:
        return
    files, _used = echo_writes(commands)
    configs = sorted(path for path in files if APT_FILE.match(path))
    # Determine if late_command writes no APT configuration
    if not configs:
        failures.append("updates: preseed/late_command writes no /target/etc/apt/apt.conf.d/ file with echo")
        return
    # Collect the settings by lower-case key, as APT compares them; later files and later lines win
    values = {}
    patterns = []
    # Iterate over the files in the order APT reads them
    for path in configs:
        name = os.path.basename(path)
        in_patterns = False
        # Iterate over the lines
        for line in files[path]:
            text = line.strip()
            # Determine if the line is blank or a comment
            if not text or text.startswith("//"):
                continue
            # Determine if the line is inside the Origins-Pattern list
            if in_patterns:
                # Determine if the list ends, or the line is one pattern
                if text in ("};", "}"):
                    in_patterns = False
                elif re.match(r'^"[^"]*";$', text):
                    patterns.append(text[1:-2])
                else:
                    failures.append(f"updates: {name} has '{text}' in Origins-Pattern; the checks read only one \"pattern\"; per line")
                continue
            # Determine if the line opens the Origins-Pattern list
            if re.match(r"^Unattended-Upgrade::Origins-Pattern\s*\{$", text, re.IGNORECASE):
                in_patterns = True
                continue
            match = re.match(r'^([A-Za-z0-9:_-]+)\s+"([^"]*)"\s*;$', text)
            # Determine if the line isn't a simple setting
            if not match:
                failures.append(f"updates: {name} has '{text}', which isn't a form the checks read (a 'Name \"value\";' setting, a // comment, or the Origins-Pattern list)")
                continue
            key = match.group(1).lower()
            # Determine if the key is one the checks don't know
            if key not in APT_KEYS:
                failures.append(f"updates: {name} sets {match.group(1)}, which the checks don't know; add it to APT_KEYS in Tests/Linux/Debian/pscheck.py only after checking it doesn't stop updates or turn on reboots")
                continue
            values[key] = (match.group(2), name)
        # Determine if the list is never closed
        if in_patterns:
            failures.append(f"updates: {name} doesn't close its Origins-Pattern list")
    # Iterate over the settings that must be daily
    for key in ("APT::Periodic::Update-Package-Lists", "APT::Periodic::Unattended-Upgrade"):
        value, name = values.get(key.lower(), (None, None))
        # Determine if the setting is missing or not daily
        if value != "1":
            failures.append(f"updates: {key} is {value!r} in the late_command APT files, expected \"1\"")
        # ElseIf determine if a file the package writes later would override it
        elif name < "50unattended-upgrades":
            failures.append(f"updates: {key} is set in {name}, which APT reads before the package's 20auto-upgrades or 50unattended-upgrades; name it 52... or later")
    value, name = values.get("unattended-upgrade::automatic-reboot", (None, None))
    # Determine if automatic reboots aren't explicitly off
    if value is None or value.lower() not in ("false", "0"):
        failures.append(f"updates: Unattended-Upgrade::Automatic-Reboot is {value!r}, expected \"false\"")
    # ElseIf determine if the setting is read before the package's file
    elif name < "50unattended-upgrades":
        failures.append(f"updates: Unattended-Upgrade::Automatic-Reboot is set in {name}, which APT reads before 50unattended-upgrades; name it 52... or later")
    release = re.match(r"^Debian\s+(\d+)", preseed.header_field("Version") or "")
    codename = CODENAMES.get(release.group(1)) if release else None
    # Determine if the release is known
    if codename:
        # Iterate over the suites unattended-upgrades must cover
        for suite in (codename, codename + "-security", codename + "-updates"):
            label = "Debian-Security" if suite.endswith("-security") else "Debian"
            allowed = {"origin=Debian", f"codename={suite}", f"label={label}"}
            # Determine if no pattern covers the suite with nothing but fields Debian's archive matches
            if not any({"origin=Debian", f"codename={suite}"} <= set(pattern.split(",")) <= allowed for pattern in patterns):
                failures.append(f"updates: no Unattended-Upgrade::Origins-Pattern covers origin=Debian,codename={suite} (with at most label={label})")


def check_firewall(preseed, failures):
    """Firewall commands that work during the install."""
    # Iterate over the command settings
    for question in COMMAND_SETTINGS:
        # Iterate over the simple commands
        for command in preseed.commands(question) or []:
            # Determine if the command is compound
            if command.kind != "simple":
                continue
            words = command.words
            names = [os.path.basename(word) for word in words]
            # Determine if the command is firewall-cmd, which needs the running service
            if "firewall-cmd" in names:
                failures.append(f"firewall: 'firewall-cmd' in {question} (the firewall service isn't running during the install)")
            # Determine if the command is firewall-offline-cmd
            if "firewall-offline-cmd" in names:
                # Determine if it has the option that doesn't exist
                if "--permanent" in words:
                    failures.append(f"firewall: 'firewall-offline-cmd --permanent' in {question} (no such option)")
                # Determine if it runs in the installer instead of the installed system
                if names[leading_assignments(words)] == "firewall-offline-cmd":
                    failures.append(f"firewall: 'firewall-offline-cmd' in {question} runs in the installer; use 'in-target firewall-offline-cmd'")


# OpenZFS ignores a zfs_arc_max below 64 MiB (zfs(4), OpenZFS 2.2)
ARC_FLOOR = 67108864
# The packages that install OpenZFS on Debian; zfsutils-linux recommends zfs-dkms, which the installer installs with it
ZFS_PACKAGES = ("zfs-dkms", "zfsutils-linux")


def debian_package(word):
    """Return a package argument without its architecture, version or release (zfsutils-linux:amd64 gives zfsutils-linux)."""
    return re.split(r"[:=/]", word, maxsplit=1)[0]


def arc_ok(value):
    """Return True if a zfs_arc_max value is a whole number of bytes that OpenZFS honours (at least 64 MiB)."""
    return bool(re.match(r"^[1-9][0-9]*$", value or "")) and int(value) >= ARC_FLOOR


def check_zfs(preseed, failures):
    """OpenZFS with DKMS: kernel headers, the contrib component and an ARC cap (lab improvements plan)."""
    packages = [debian_package(word) for word in preseed.get("pkgsel/include", "").split()]
    late = preseed.commands("preseed/late_command") or []
    # Iterate over late_command's simple commands; add what apt-get, apt or aptitude installs (in-target or not)
    for command in late:
        # Determine if the command is compound
        if command.kind != "simple":
            continue
        base, arguments = command_name(command.words)
        # Determine if the command installs packages
        if base in ("apt-get", "apt", "aptitude") and "install" in arguments:
            packages += [debian_package(word) for word in arguments if not word.startswith("-") and word != "install"]
    # The kernel command line overrides modprobe.d; iterate over the settings' raw lines
    for line in preseed.raw:
        # Iterate over the zfs.zfs_arc_max values on lines that aren't comments
        for value in [] if line.startswith("#") else re.findall(r"\bzfs\.zfs_arc_max=([^\s'\";]*)", line):
            # Determine if the value isn't a cap OpenZFS honours
            if not arc_ok(value):
                failures.append(f"zfs: the kernel command line sets zfs.zfs_arc_max={value}, which overrides modprobe.d and isn't a cap of at least 64 MiB")
    names = [name for name in ZFS_PACKAGES if name in packages]
    # Determine if the preseed doesn't install ZFS
    if not names:
        return
    name = names[0]
    # Determine if the kernel headers are missing, so a new kernel would get no module
    if "linux-headers-amd64" not in packages:
        failures.append(f"zfs: pkgsel/include has {name} but not linux-headers-amd64, so DKMS can't build the module for a new kernel and it would boot without ZFS")
    # Determine if the contrib component, where ZFS lives, isn't turned on
    if preseed.get("apt-setup/contrib") != "true":
        failures.append(f"zfs: pkgsel/include has {name}, which is in contrib, but apt-setup/contrib is {preseed.get('apt-setup/contrib')!r}, not 'true'")
    written, used = echo_writes(late)
    # Iterate over the command settings; only the echo writes the checks read may change modprobe.d
    for question in COMMAND_SETTINGS:
        commands = preseed.commands(question) or []
        # Iterate over the commands and their redirections
        for index, command in enumerate(commands):
            targets = [(number, normalise(target.text)) for number, (_operator, target) in enumerate(command.redirects)]
            # Determine if a redirection writes modprobe.d in a form the checks don't read
            if any("modprobe.d" in path and not (question == "preseed/late_command" and (index, number) in used) for number, path in targets) \
                    or (command.kind == "simple" and any("modprobe.d" in normalise(word) for word in command.words)):
                failures.append(f"zfs: {question} runs '{shorten(command.words) if command.words else command.kind}' on modprobe.d; only the top-level echo writes the checks read may change it")
    # modprobe reads its folder's files in name order, and the last zfs_arc_max it passes wins
    folder = "/target/etc/modprobe.d/"
    paths = sorted((path for path in written if path.startswith(folder) and path.endswith(".conf")), key=os.path.basename)
    arc = None
    # Iterate over the lines of the echo-written modprobe.d files, in reading order
    for line in (line for path in paths for line in written[path]):
        words = line.split()
        # Determine if the line sets options for zfs; keep its last zfs_arc_max
        if words[:2] == ["options", "zfs"]:
            arc = next((word.partition("=")[2] for word in reversed(words[2:]) if word.startswith("zfs_arc_max=")), arc)
    lines = written.get("/target/etc/modprobe.d/zfs.conf", [])
    # Determine if zfs.conf doesn't cap the ARC, or a later line or file leaves it uncapped
    if not any(re.match(r"^options\s+zfs\s+(.*\s)?zfs_arc_max=[1-9][0-9]*(\s|$)", line.strip()) for line in lines) \
            or not arc_ok(arc):
        failures.append(f"zfs: late_command doesn't echo 'options zfs zfs_arc_max=<bytes>' (at least 64 MiB) into /target/etc/modprobe.d/zfs.conf as the last value read (got {arc!r}), so the ARC would take half of the RAM")


def check_syntax(preseed, failures):
    """Guard against differences between the installer's parser and debconf's."""
    # Determine if the file has carriage returns
    if preseed.has_cr:
        failures.append("syntax: the file has CRLF line endings; use LF")
    # Iterate over the raw lines
    for number, line in enumerate(preseed.raw, 1):
        # Determine if the line is a column-1 comment or blank
        if line.startswith("#") or line.strip() == "":
            continue
        # Determine if the line is an indented comment
        if line.lstrip().startswith("#"):
            failures.append(f"syntax: line {number} is an indented comment, which the installer reads as a setting")
            continue
        body = line[:-1] if line.endswith("\\") else line
        # Determine if a backslash is followed by spaces at the end of the line
        if re.search(r"\\\s+$", line):
            failures.append(f"syntax: line {number} has spaces after its final backslash, so it doesn't continue on the next line")
        # ElseIf determine if the line has a backslash that isn't a line continuation
        elif "\\" in body:
            failures.append(f"syntax: line {number} has a backslash that isn't at the end of the line")
        # Determine if the line has characters the installer's parser expands as file names
        if re.search(r"[*?\[]", line):
            failures.append(f"syntax: line {number} has '*', '?' or '[', which the installer's parser expands as file names")
        # Determine if a continued line is followed by a comment or blank line
        if line.rstrip().endswith("\\") and number < len(preseed.raw):
            following = preseed.raw[number]
            # Determine if the next line is blank or a comment
            if following.strip() == "" or following.lstrip().startswith("#"):
                failures.append(f"syntax: line {number} ends with a backslash but line {number + 1} is blank or a comment, which the two parsers join differently")
    # Iterate over the problems found while parsing
    for problem in preseed.problems:
        failures.append(problem)
    # Iterate over the questions set more than once
    for question, first, second in preseed.duplicates:
        failures.append(f"duplicate: {question} is set on line {first} and again on line {second}; the last one wins")


def lint(preseed):
    """Run every policy and regression check; return the failures."""
    failures = []
    check_syntax(preseed, failures)
    check_shell(preseed, failures)
    check_requirements(preseed, failures)
    check_passwords(preseed, failures)
    check_https(preseed, failures)
    check_network(preseed, failures)
    check_disk(preseed, failures)
    check_lvm_size(preseed, failures)
    check_layout_fits(preseed, failures)
    check_config_writes(preseed, failures)
    check_ssh(preseed, failures)
    check_lab_key(preseed, failures)
    check_updates(preseed, failures)
    check_firewall(preseed, failures)
    check_zfs(preseed, failures)
    return failures


def main(argv):
    """Run a subcommand; see the module docstring."""
    # Determine if the arguments are wrong
    if len(argv) < 2 or argv[0] not in ("version", "extract", "lint"):
        # Arguments are wrong; print the usage and return 2
        print(__doc__, file=sys.stderr)
        return 2
    preseed = Preseed(argv[1])
    # Determine if the subcommand is version
    if argv[0] == "version":
        # Try to print the release
        try:
            print(version(preseed))
            # Success
        except ValueError as error:
            # Failure; report it and return 1
            print(error, file=sys.stderr)
            return 1
        # Return
        return 0
    # Determine if the subcommand is extract
    if argv[0] == "extract":
        # Iterate over the command settings; write each to its own file
        for question, file_name in COMMAND_SETTINGS.items():
            text = preseed.get(question)
            # Determine if the setting is present
            if text:
                path = os.path.join(argv[2], file_name)
                with open(path, "w", encoding="utf-8", newline="\n") as handle:
                    handle.write(f"# {question}\n{text}\n")
                print(f"sh {path}")
        # Return
        return 0
    failures = lint(preseed)
    # Iterate over the failures; print each
    for failure in failures:
        print(failure)
    # Return 1 if anything failed
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
