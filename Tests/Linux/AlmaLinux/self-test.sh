#!/bin/sh
# Self-test for run-tests.sh in this folder: checks that the suite catches what
# it claims to catch.
#
# No broken kickstart is kept in the repo. Instead, each case copies the lab
# kickstart, or one of the two guests in fixtures/ (copies of
# OZO-Kickstart-Library's, which only test the checker), into a temporary
# folder, breaks it with a text substitution, runs run-tests.sh on that folder,
# and checks both the exit code and the expected FAIL message. A substitution
# that doesn't apply (for example because the kickstart changed) stops the
# self-test with exit 2, so a case can't pass by testing an unbroken file; so
# does one whose text is found more than once (sub only), so it can't break a
# different line, such as a comment, from the one intended.
#
# Cases, by family:
#   baseline  a green run of the real kickstarts
#   x01-x08   a missing tool (exit 2), an empty folder, a lint or extract
#             step that fails, a self-test that ends early, fails or
#             passes, and no files left behind
#   m01-m22   one broken copy per main check: the header and release,
#             ksvalidator, ShellCheck, the password expiry, HTTPS, the
#             AppStream repo, firewall commands and duplicate lines
#   v01-v02   a repo line for another release
#   c01       CRLF line endings
#   u01       an inst.ks= that differs from the header URL
#   h01-h10   holes found in Contesta's first audit
#   t01-t39   holes found in later audits (password expiry and shell), and
#             the lab VM's expiry and SSH drop-in, first in %post (t36-t39)
#   n01-n20   the lab VM's pinned network, host name and disk, where a
#             consistent change everywhere must still fail, and renamed
#             copies of the lab file
#   g01-g78   the lab VM's guard: the disk (g01-g13, g51-g62), Hyper-V
#             virtual machines only (g14-g20), the message and the wait when
#             it refuses an install (g21-g25), the ISO's SSH public key
#             (g26-g31), 'or try again' for a wrong disk only (g32-g33), a
#             wait that never ends or spins (g34-g36, g38-g40, g50), a key
#             with no newline (g37), no other script before the disks are
#             partitioned (g41-g42), the reason shown (g43-g47), the SMBIOS
#             strings matched exactly (g48-g49), udevadm settle before the
#             disks are listed (g63-g64), as a command with a timeout
#             (g65-g67) whose failure is ignored (g68), at the top level, in
#             the foreground and without -E or --exit-if-exists (g69-g72),
#             and the chosen disk logged by name, only once it is named
#             (g73-g75), a log line that can't be written never stopping
#             the install (g76-g77), and no log when the disk's file can't
#             be written (g78)
#   key01-key33  the %post section that adds the ISO's SSH public key for
#             root and logs its fingerprint; with it, root's password locked
#             and not expired (key16-key24), no key joined to a line (key25),
#             and the check that authorized_keys ends with the keys, with
#             the lock and un-expiry only after it, once each, unconditional
#             (key26-key33)
#   e01-e06   a %post that stops at the first failed command
#   s01-s14   the lab VM's SSH drop-in, and keys only in any other file
#   a01-a20   automatic updates (a14 is a guest; the rest are the lab VM)
#   l01-l35   the lab VM's tooling: the clock in UTC, MariaDB on localhost
#             (in a server group, as the last value read, and when dnf
#             installs it), ZFS's ARC cap (the last value read, at least
#             64 MiB, not overridden on the kernel line) and loading at
#             boot; and pinned downloads: no package from a URL, the
#             SHA-256 check, repo_gpgcheck, no signature check turned off,
#             and git clones only through clone_pinned
#   f01-f05   the guests' firmware: reqpart, no fixed /boot/efi or biosboot
#   p01-p22   copies that must pass (p02-p04 are unused)
#   d01-d03   discovery: an upper-case extension, a symbolic link, a subfolder
# Expected messages start with "FAIL: " or name a failure only the checks
# print, so an "ok:" line can't satisfy them.
#
# Requirements: the same as run-tests.sh. Run from the repo root, inside the
# WSL distro AlmaLinux-10 or any EL host:
#   sh Tests/Linux/AlmaLinux/self-test.sh
# run-tests.sh runs this self-test too when it's called with no folder.
# It exits 0 if every case passes, 1 if any case fails, and 2 if a case
# couldn't be built.

# main function; holds the whole script, so the shell reads all of it before it runs any, and a change to the file during a run can't cut the run short. Its body isn't indented, because some of its strings span lines
main() {
# Treat unset variables as errors
set -u

# Set paths
TESTS_DIR=$(cd "$(dirname "$0")" && pwd) || exit 2
REPO_DIR=$(dirname "$(dirname "$(dirname "$TESTS_DIR")")")
RUN_TESTS="$TESTS_DIR/run-tests.sh"
G9="$TESTS_DIR/fixtures/guest.onezeroone.dev-ks.cfg"
G10="$TESTS_DIR/fixtures/ozo-almalinux-10-guest-ks.cfg"
LAB="$REPO_DIR/Builds/AlmaLinux/ozo-linux-lab-almalinux-10-vm.cfg"

# Create a work directory, removed on exit
WORK_DIR=$(mktemp -d) || exit 2
trap 'rm -rf "$WORK_DIR"' EXIT

# Control variables; count the cases
PASSED=0
FAILED=0
CASE_DIR=""
CASE_FILE=""

# new_case function; start a case with a copy of a kickstart (usage: new_case <name> <source> [<file name>])
new_case() {
    CASE_DIR="$WORK_DIR/$1"
    mkdir -p "$CASE_DIR"
    CASE_FILE="$CASE_DIR/${3:-$(basename "$2")}"
    # Copy the kickstart with LF line endings, so substitutions match
    tr -d '\r' < "$2" > "$CASE_FILE"
}

# sub function; replace the only match of <old> with <new> in a file, or stop the self-test if there's none or more than one; \n in <old> and <new> is a newline (usage: sub <old> <new> [<file>])
sub() {
    # Determine if the substitution fails
    if ! python3 -I -c '
import sys
path, old, new = sys.argv[1], sys.argv[2].replace("\\n", "\n"), sys.argv[3].replace("\\n", "\n")
with open(path, encoding="utf-8") as handle:
    text = handle.read()
if text.count(old) != 1:
    sys.exit(1)
with open(path, "w", encoding="utf-8", newline="\n") as handle:
    handle.write(text.replace(old, new, 1))
' "${3:-$CASE_FILE}" "$1" "$2"; then
        # Substitution didn't apply, or could apply to another line; stop, because the case would test an unbroken file or the wrong line
        echo "ERROR: case '$(basename "$CASE_DIR")': '$1' not found, or found more than once, in ${3:-$CASE_FILE}" >&2
        exit 2
    fi
}

# suball function; replace every match of <old> with <new> in the case file, or stop the self-test (usage: suball <old> <new>)
suball() {
    # Determine if the substitution fails
    if ! python3 -I -c '
import sys
path, old, new = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, encoding="utf-8") as handle:
    text = handle.read()
if old not in text:
    sys.exit(1)
with open(path, "w", encoding="utf-8", newline="\n") as handle:
    handle.write(text.replace(old, new))
' "$CASE_FILE" "$1" "$2"; then
        # Substitution didn't apply; stop, because the case would test an unbroken file
        echo "ERROR: case '$(basename "$CASE_DIR")': '$1' not found in $CASE_FILE" >&2
        exit 2
    fi
}

# wrapped function; run the suite with python3 wrapped so one kscheck.py subcommand fails silently, and check the message (usage: wrapped <name> <subcommand> <message>)
wrapped() {
    CASE_DIR="$WORK_DIR/$1"
    mkdir -p "$CASE_DIR/bin" "$CASE_DIR/ks"
    copy="$CASE_DIR/ks/ozo-almalinux-10-guest-ks.cfg"
    tr -d '\r' < "$G10" > "$copy"
    # Write a python3 that exits 1 with no output for the given subcommand and runs the real one otherwise; the $ is the wrapper's text
    # shellcheck disable=SC2016
    printf '#!/bin/sh\nif [ "$3" = "%s" ]; then exit 1; fi\nexec "%s" "$@"\n' "$2" "$(command -v python3)" > "$CASE_DIR/bin/python3"
    chmod +x "$CASE_DIR/bin/python3"
    PATH="$CASE_DIR/bin:$PATH" sh "$RUN_TESTS" "$CASE_DIR/ks" > "$WORK_DIR/$1.log" 2>&1
    got=$?
    # Determine if the suite exited 1 with the message
    if [ "$got" -eq 1 ] && grep -F -q -e "$3" "$WORK_DIR/$1.log"; then
        # Suite caught it; count the case as passed
        PASSED=$((PASSED + 1))
        echo "  ok: $1"
    else
        # Suite missed it; show its output and count the case as failed
        FAILED=$((FAILED + 1))
        echo "  FAIL: $1: exit $got, expected 1 with '$3'"
        sed 's/^/    | /' "$WORK_DIR/$1.log"
    fi
}

# stubbed function; run the whole suite on a small copy of the repo whose self-test.sh is one command, and check the exit code and message (usage: stubbed <name> <command> <exit code> <message>)
stubbed() {
    CASE_DIR="$WORK_DIR/$1"
    mkdir -p "$CASE_DIR/Tests/Linux/AlmaLinux" "$CASE_DIR/Builds/AlmaLinux"
    cp "$RUN_TESTS" "$TESTS_DIR/kscheck.py" "$CASE_DIR/Tests/Linux/AlmaLinux/"
    copy="$CASE_DIR/Builds/AlmaLinux/$(basename "$LAB")"
    tr -d '\r' < "$LAB" > "$copy"
    printf '%s\n' "$2" > "$CASE_DIR/Tests/Linux/AlmaLinux/self-test.sh"
    sh "$CASE_DIR/Tests/Linux/AlmaLinux/run-tests.sh" > "$WORK_DIR/$1.log" 2>&1
    got=$?
    # Determine if the suite gave the expected exit code and message
    if [ "$got" -eq "$3" ] && grep -F -q -e "$4" "$WORK_DIR/$1.log"; then
        # Suite caught it; count the case as passed
        PASSED=$((PASSED + 1))
        echo "  ok: $1"
    else
        # Suite missed it; show its output and count the case as failed
        FAILED=$((FAILED + 1))
        echo "  FAIL: $1: exit $got, expected $3 with \"$4\""
        sed 's/^/    | /' "$WORK_DIR/$1.log"
    fi
}

# expect function; run the suite on the case folder and check its exit code and messages (usage: expect <exit code> [<message>...])
expect() {
    want=$1
    shift
    name=$(basename "$CASE_DIR")
    sh "$RUN_TESTS" "$CASE_DIR" > "$WORK_DIR/$name.log" 2>&1
    got=$?
    problems=""
    # Determine if the exit code is wrong
    if [ "$got" -ne "$want" ]; then
        # Exit code is wrong; record it
        problems="exit $got, expected $want"
    fi
    # Iterate over the expected messages; record any that are missing
    for message in "$@"; do
        # Determine if the message is missing
        if ! grep -F -q -e "$message" "$WORK_DIR/$name.log"; then
            # Message is missing; record it
            problems="$problems; missing '$message'"
        fi
    done
    # Determine if the case passed
    if [ -z "$problems" ]; then
        # Case passed; count it
        PASSED=$((PASSED + 1))
        echo "  ok: $name"
    else
        # Case failed; show the suite's output and count it
        FAILED=$((FAILED + 1))
        echo "  FAIL: $name: ${problems#; }"
        sed 's/^/    | /' "$WORK_DIR/$name.log"
    fi
}

# Print the heading
echo "== self-test of Tests/Linux/AlmaLinux/run-tests.sh"

# Baseline: the lab kickstart and the guest fixtures pass
CASE_DIR="$WORK_DIR/baseline"
mkdir -p "$CASE_DIR"
# Iterate over the kickstarts; copy each with LF line endings
for source in "$G9" "$G10" "$LAB"; do
    copy="$CASE_DIR/$(basename "$source")"
    tr -d '\r' < "$source" > "$copy"
done
expect 0 "SUMMARY: all checks passed for 3 kickstart(s)."

# The suite trusts the self-test only if it exits 0 and says that every case passed
stubbed x05-self-test-ends-early "exit 0" 1 "FAIL self-test.sh: it exited 0 without saying that all its cases passed"
stubbed x06-self-test-fails "echo 'SELF-TEST: all 5 case(s) passed.'; exit 1" 1 "FAIL self-test.sh: the suite doesn't catch everything it should"
stubbed x07-self-test-passes "echo 'SELF-TEST: all 5 case(s) passed.'; exit 0" 0 "SUMMARY: all checks passed for 1"

# The suite leaves nothing in the temporary folder: each ksvalidator run writes a copy of the kickstart there and keeps it.
# (A guest, because the lab file's guard runs as nobody, who can't enter this folder)
new_case x08-no-files-left "$G10"
mkdir "$CASE_DIR/tmp"
TMPDIR="$CASE_DIR/tmp" sh "$RUN_TESTS" "$CASE_DIR" > "$WORK_DIR/x08.log" 2>&1
got=$?
left=$(ls -A "$CASE_DIR/tmp")
# Determine if the suite passed and left nothing
if [ "$got" -eq 0 ] && [ -z "$left" ]; then
    # Suite left nothing; count the case as passed
    PASSED=$((PASSED + 1))
    echo "  ok: x08-no-files-left"
else
    # Suite failed or left files; show them and count the case as failed
    FAILED=$((FAILED + 1))
    echo "  FAIL: x08-no-files-left: exit $got, expected 0; left in the temporary folder: $left"
    sed 's/^/    | /' "$WORK_DIR/x08.log"
fi

# A missing tool: each required tool in turn is left off PATH
SH=$(command -v sh)
# Iterate over the required tools; leave each one out in turn
for missing in ksvalidator shellcheck python3; do
    name="x01-missing-$missing"
    CASE_DIR="$WORK_DIR/$name"
    mkdir -p "$CASE_DIR/bin"
    # Iterate over the other tools; link each into the case's bin folder
    for tool in dirname ksvalidator shellcheck python3; do
        # Determine if this is the tool left out
        if [ "$tool" != "$missing" ]; then
            ln -s "$(command -v "$tool")" "$CASE_DIR/bin/$tool"
        fi
    done
    # Run the suite with only that bin folder on PATH
    PATH="$CASE_DIR/bin" "$SH" "$RUN_TESTS" "$G10" > "$WORK_DIR/$name.log" 2>&1
    got=$?
    # Determine if the suite exited 2 and named the missing tool
    if [ "$got" -eq 2 ] && grep -F -q "ERROR: '$missing' not found" "$WORK_DIR/$name.log"; then
        # Suite caught the missing tool; count the case as passed
        PASSED=$((PASSED + 1))
        echo "  ok: $name"
    else
        # Suite missed the missing tool; show its output and count the case as failed
        FAILED=$((FAILED + 1))
        echo "  FAIL: $name: exit $got, expected 2 with \"ERROR: '$missing' not found\""
        sed 's/^/    | /' "$WORK_DIR/$name.log"
    fi
done

# An empty folder
CASE_DIR="$WORK_DIR/x02-empty"
mkdir -p "$CASE_DIR"
expect 1 "ERROR: no *.cfg files found"

# Version detection
new_case m09-header-wrong-release "$G10"
sub "# Version     : RHEL10" "# Version     : RHEL9"
expect 1 "header says RHEL9 but url is release 10"
new_case m10-no-header "$G10"
sub "# Version     : RHEL10\n" ""
expect 1 "version: no '# Version : RHELn' header line"
new_case h06-mirrorlist-wrong-header "$LAB"
sub "# Version     : RHEL10" "# Version     : RHEL9"
sub 'url --url="https://repo.almalinux.org/almalinux/10/BaseOS/x86_64/os/"' 'url --mirrorlist="https://mirrors.almalinux.org/mirrorlist/10/baseos"'
expect 1 "version: header says RHEL9 but url is release 10"
new_case h07-appstream-wrong-release "$G10"
sub "almalinux/10/AppStream" "almalinux/9/AppStream"
expect 1 "version: header says RHEL10 but repo AppStream is release 9"
new_case h10-cdrom "$G10"
sub "# Version     : RHEL10" "# Version     : RHEL9"
sub 'url --url="https://repo.almalinux.org/almalinux/10/BaseOS/x86_64/os/"' "cdrom"
expect 1 "version: can't derive the release: no url line"
new_case v01-repo-no-release "$G10"
sub "almalinux/10/AppStream" "almalinux/AppStream"
expect 1 "version: can't derive the release from repo AppStream"

# ksvalidator
new_case m14-unknown-command "$G10"
sub "text\n" "text\nfoobarcommand\n"
expect 1 "FAIL: ksvalidator -e -v RHEL10"
new_case m15-deprecated-command "$G9"
sub "text\n" "text\ninstall\n"
expect 1 "FAIL: ksvalidator -e -v RHEL9"

# ShellCheck on the script sections
new_case m13-shellcheck-bash "$G10"
# The $ is kickstart text, not a shell expansion
# shellcheck disable=SC2016
sub "systemctl enable dnf-automatic.timer" 'systemctl enable dnf-automatic.timer\nrm -rf $TARGET/*'
expect 1 "FAIL: shellcheck -s bash"
new_case m21-shellcheck-sh "$G10"
# The $ is kickstart text, not a shell expansion
# shellcheck disable=SC2016
sub "%post --interpreter" '%pre\n[[ -n $x ]] && echo hi\n%end\n%post --interpreter'
expect 1 "FAIL: shellcheck -s sh"

# Policy: the password expiry is missing
POLICY_USER="policy: account 'user' has a password but no chroot bash or sh %post has a top-level 'chage -d 0 user'"
JOINED_USER="policy: 'chage -d 0 user' is nested in a block or joined with &&, ||, | or &"
new_case m01-no-chage "$G10"
sub "chage -d 0 user\n" ""
expect 1 "$POLICY_USER"
new_case m02-chage-commented "$G10"
sub "chage -d 0 user" "# chage -d 0 user"
expect 1 "$POLICY_USER"
new_case m03-chage-nochroot "$G10"
sub "chage -d 0 user\n\n%end" "%end\n%post --nochroot\nchage -d 0 user\n%end"
expect 1 "$POLICY_USER"
new_case m04-chage-in-pre "$G10"
sub "chage -d 0 user\n\n%end" "%end\n%pre\nchage -d 0 user\n%end"
expect 1 "$POLICY_USER"
new_case m05-chage-or-true "$G10"
sub "chage -d 0 user" "chage -d 0 user || true"
expect 1 "$JOINED_USER"
new_case m06-lab-no-chage "$LAB"
sub "chage -d 0 root\n" ""
expect 1 "policy: account 'root' has a password"
new_case m07-lab-iscrypted-no-chage "$LAB"
# The $ is kickstart text, not a shell expansion
# shellcheck disable=SC2016
sub "rootpw --plaintext password" 'rootpw --iscrypted $6$abc$def'
sub "chage -d 0 root\n" ""
expect 1 "policy: account 'root' has a password"
new_case m08-chage-wrong-user "$G10"
sub "chage -d 0 user" "chage -d 0 users"
expect 1 "$POLICY_USER"
new_case m19-new-user-no-chage "$G10"
sub '--gecos="Standard User"' '--gecos="Standard User"\nuser --name=bob --password=password'
expect 1 "policy: account 'bob' has a password"
new_case h01-chage-in-heredoc "$G10"
sub "chage -d 0 user\n" "cat > /dev/null <<'EOF'\nchage -d 0 user\nEOF\n"
expect 1 "$POLICY_USER"
new_case h02-chage-in-if-false "$G10"
sub "chage -d 0 user\n" "if false; then\n  chage -d 0 user\nfi\n"
expect 1 "$JOINED_USER"
new_case h08-chage-in-python-post "$G10"
sub "chage -d 0 user\n\n%end" "%end\n%post --interpreter=/usr/bin/python3\nchage -d 0 user\n%end"
expect 1 "$POLICY_USER"

# Policy: a failed expiry could go unnoticed
new_case h03-chage-masked-no-set-e "$G10"
sub "set -euo pipefail\n" ""
sub "chage -d 0 user\n" "chage -d 0 user\nsystemctl daemon-reload\n"
expect 1 "policy: 'chage -d 0 user' isn't the last command and 'set -e' isn't in effect before it"
new_case h04-no-erroronfail "$G10"
sub "bash --erroronfail --log" "bash --log"
expect 1 "policy: the %post with 'chage -d 0 user' has no --erroronfail"
new_case h09-exit-after-chage "$G10"
sub "set -euo pipefail\n" ""
sub "chage -d 0 user" "chage -d 0 user\nexit 0"
expect 1 "policy: 'chage -d 0 user' isn't the last command and 'set -e' isn't in effect before it"
new_case p01-lab-set-e-then-command "$LAB"
sub "dracut -f --regenerate-all\n" "dracut -f --regenerate-all\nsystemctl daemon-reload\n"
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."
new_case p05-lab-no-set-e-then-command "$LAB"
sub "sees it\nset -euo pipefail\n" "sees it\n"
sub "chage -d 0 root\n" "chage -d 0 root\nsystemctl daemon-reload\n"
expect 1 "policy: 'chage -d 0 root' isn't the last command and 'set -e' isn't in effect before it"

# Policy: a password set outside the user and rootpw commands
new_case h05-chpasswd "$G10"
sub "user --groups=wheel --name=user --password=password" "user --groups=wheel --name=user"
sub "chage -d 0 user\n" "echo 'user:password' | chpasswd\n"
expect 1 "policy: a script sets a password with 'chpasswd'"
new_case t20-passwd-stdin "$G10"
sub "chage -d 0 user" "echo password | passwd --stdin bob\nchage -d 0 user"
expect 1 "policy: a script sets a password with 'passwd --stdin'"
new_case t21-usermod-p "$G10"
sub "chage -d 0 user" "usermod -p 'x' bob\nchage -d 0 user"
expect 1 "policy: a script sets a password with 'usermod -p'"
new_case t22-useradd-p "$G10"
sub "chage -d 0 user" "useradd -p 'x' bob\nchage -d 0 user"
expect 1 "policy: a script sets a password with 'useradd -p'"

# HTTPS and the AppStream repo
new_case m11-http-repo "$G10"
sub "--baseurl=https://" "--baseurl=http://"
expect 1 "https: repo AppStream uses 'http://"
new_case m20-http-url "$G9"
sub 'url --url="https://' 'url --url="http://'
expect 1 "https: url uses 'http://"
new_case m12-appstream-baseos "$LAB"
sub "10/AppStream/x86_64" "10/BaseOS/x86_64"
expect 1 "appstream: repo AppStream points at"

# Firewall commands
new_case m17-firewall-cmd "$G10"
sub "chage -d 0 user" "firewall-cmd --add-service=http\nchage -d 0 user"
expect 1 "firewall: 'firewall-cmd' in %post"
new_case m18-offline-permanent "$G10"
sub "chage -d 0 user" "firewall-offline-cmd --permanent --add-service=http\nchage -d 0 user"
expect 1 "firewall: 'firewall-offline-cmd --permanent' (no such option)"

# Duplicate single-instance commands
new_case m16-duplicate-services "$G10"
sub 'services --enabled="chronyd,sshd"' 'services --enabled="chronyd"\nservices --enabled="sshd"'
expect 1 "duplicate: 2 'services' lines"
new_case m22-duplicate-network "$G10"
sub "network --bootproto=dhcp --hostname=almalinux" "network --bootproto=dhcp\nnetwork --hostname=almalinux"
expect 1 "duplicate: 2 'network' lines without --device"

# Discovery: upper-case extension, symbolic link and subfolder
new_case d01-uppercase-extension "$G10" x.CFG
sub "chage -d 0 user\n" ""
expect 1 "FAIL x.CFG: $POLICY_USER"
new_case d02-symbolic-link "$G10" real.txt
sub "chage -d 0 user\n" ""
ln -s real.txt "$CASE_DIR/link.cfg"
expect 1 "FAIL link.cfg: $POLICY_USER"
new_case d03-subfolder "$G10"
mkdir -p "$CASE_DIR/sub"
mv "$CASE_FILE" "$CASE_DIR/sub/x.cfg"
sub "chage -d 0 user\n" "" "$CASE_DIR/sub/x.cfg"
expect 1 "FAIL sub/x.cfg: $POLICY_USER"

# Runner branches: a lint or extract step that fails without saying why
wrapped x03-silent-lint lint "FAIL: policy and regression checks failed with no output"
wrapped x04-extract-fails extract "FAIL: could not extract the script sections"

# Policy: holes in the password expiry found in Contesta's audits (t cases) and copies that must pass (p cases)
POLICY_ROOT="policy: account 'root' has a password but no chroot bash or sh %post has a top-level 'chage -d 0 root'"
JOINED_ROOT="policy: 'chage -d 0 root' is nested in a block or joined with &&, ||, | or &"
UNSET_ROOT="policy: 'chage -d 0 root' isn't the last command and 'set -e' isn't in effect before it"
new_case t01-chage-after-comment "$LAB"
sub "chage -d 0 root\n" "true # ; chage -d 0 root\n"
expect 1 "$POLICY_ROOT"
new_case t02-set-plus-e-after-subshell "$LAB"
# The $ is shell text in the kickstart, not an expansion here
# shellcheck disable=SC2016
sub "chage -d 0 root\n" 'x=$(date); set +e; echo "$x"; chage -d 0 root; true\n'
expect 1 "$UNSET_ROOT"
new_case t03-set-plus-e-in-group "$LAB"
sub "chage -d 0 root\n" "{ set +e; }\nchage -d 0 root\ntrue\n"
expect 1 "$UNSET_ROOT"
new_case t04-set-plus-o-errexit-in-if "$LAB"
sub "chage -d 0 root\n" "if true; then set +o errexit; fi\nchage -d 0 root\ntrue\n"
expect 1 "$UNSET_ROOT"
new_case t05-passwd-delete-after "$LAB"
sub "chage -d 0 root\n" "chage -d 0 root\npasswd -d root\n"
expect 1 "policy: 'passwd -d root' after 'chage -d 0 root' could change or undo the expiry"
new_case t06-chage-date-after "$LAB"
sub "chage -d 0 root\n" "chage -d 0 root\nchage -d 2026-01-01 root\n"
expect 1 "policy: 'chage -d 2026-01-01 root' after 'chage -d 0 root' could change or undo the expiry"
new_case t07-chpasswd-full-path-after "$LAB"
sub "chage -d 0 root\n" "chage -d 0 root\necho root:x | /usr/sbin/chpasswd\n"
expect 1 "policy: '/usr/sbin/chpasswd' after 'chage -d 0 root' could change" "FAIL: policy: a script sets a password with 'chpasswd'"
new_case t08-usermod-attached-p "$G10"
sub "chage -d 0 user" "usermod -px bob\nchage -d 0 user"
expect 1 "policy: a script sets a password with 'usermod -px'"
new_case t09-exit-before-chage "$LAB"
sub "chage -d 0 root\n" "test -d /x && exit 0\nchage -d 0 root\n"
expect 1 "policy: 'exit 0' comes before 'chage -d 0 root' and could skip it"
new_case t10-multiline-subshell-or-true "$LAB"
sub "chage -d 0 root\n" "(\n  chage -d 0 root\n) || true\n"
expect 1 "$JOINED_ROOT"
new_case t11-usermod-unlock "$G10"
sub "chage -d 0 user" "usermod -U bob\nchage -d 0 user"
expect 1 "policy: a script sets a password with 'usermod -U'"
new_case t12-chage-in-dashed-heredoc "$G10"
sub "chage -d 0 user\n" "cat > /dev/null <<END-OF\nchage -d 0 user\nEND-OF\n"
expect 1 "$POLICY_USER"
new_case t13-shadow-after "$LAB"
sub "chage -d 0 root\n" "chage -d 0 root\ncp /tmp/shadow /etc/shadow\n"
expect 1 "policy: 'cp /tmp/shadow /etc/shadow' after 'chage -d 0 root' touches the shadow file"
new_case t14-shell-after "$LAB"
sub "chage -d 0 root\n" "chage -d 0 root\nbash -c true\n"
expect 1 "policy: 'bash -c true' after 'chage -d 0 root' runs code the checks can't read"
new_case t15-python-post-after "$LAB"
sub "dracut -f --regenerate-all\n\n%end" "dracut -f --regenerate-all\n\n%end\n%post --interpreter=/usr/bin/python3\nprint(1)\n%end"
expect 1 "runs after 'chage -d 0 root' and can't be checked"
new_case t16-unbalanced-block "$LAB"
sub "chage -d 0 root\n" "if true; then\nchage -d 0 root\n"
expect 1 "FAIL: parse: can't follow %post (line"
new_case t17-negated-chage "$LAB"
sub "chage -d 0 root\n" "! chage -d 0 root\n"
expect 1 "$JOINED_ROOT"
new_case t18-background-chage "$LAB"
sub "chage -d 0 root\n" "chage -d 0 root &\n"
expect 1 "$JOINED_ROOT"
new_case t19-passwd-delete-before "$G10"
sub "chage -d 0 user" "passwd -d bob\nchage -d 0 user"
expect 1 "policy: a script sets a password with 'passwd -d'"
new_case p06-set-x-e-then-command "$G10"
sub "set -euo pipefail\n" "set -x -e\n"
sub "chage -d 0 user\n" "chage -d 0 user\nsystemctl daemon-reload\n"
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."
new_case p07-arithmetic-shift "$G10"
# The $ is shell text in the kickstart, not an expansion here
# shellcheck disable=SC2016
sub "chage -d 0 user\n" 'echo "$((1<<2))"\nchage -d 0 user\n'
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."
new_case p08-useradd-then-mkdir-p "$G10"
sub "chage -d 0 user\n" "useradd -r svc && mkdir -p /srv/svc\nchage -d 0 user\n"
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."
new_case p10-comment-after-chage "$LAB"
sub "chage -d 0 root\n" "chage -d 0 root # then passwd -d root\n"
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."
new_case p11-etc-passwd-after-chage "$LAB"
sub "chage -d 0 root\n" "chage -d 0 root\ngrep -q root /etc/passwd\n"
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."
new_case p13-chage-d0 "$LAB"
sub "chage -d 0 root\n" "chage -d0 root\n"
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."
new_case p14-chage-lastday "$LAB"
sub "chage -d 0 root\n" "chage --lastday 0 root\n"
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."
new_case t23-gshadow-after "$LAB"
sub "chage -d 0 root\n" "chage -d 0 root\ncp /tmp/gshadow /etc/gshadow\n"
expect 1 "policy: 'cp /tmp/gshadow /etc/gshadow' after 'chage -d 0 root' touches the shadow file"
new_case t24-logout-before "$LAB"
sub "chage -d 0 root\n" "test -d /x && logout\nchage -d 0 root\n"
expect 1 "policy: 'logout' comes before 'chage -d 0 root' and could skip it"
new_case t25-exec-before "$LAB"
sub "chage -d 0 root\n" "test -d /x && exec true\nchage -d 0 root\n"
expect 1 "policy: 'exec true' comes before 'chage -d 0 root' and could skip it"
new_case t26-return-before "$LAB"
sub "chage -d 0 root\n" "test -d /x && return 0\nchage -d 0 root\n"
expect 1 "policy: 'return 0' comes before 'chage -d 0 root' and could skip it"
new_case t27-newusers-after "$LAB"
sub "chage -d 0 root\n" "chage -d 0 root\nnewusers /tmp/users\n"
expect 1 "policy: 'newusers /tmp/users' after 'chage -d 0 root' could change or undo the expiry" "policy: a script sets a password with 'newusers'"
new_case t28-passwd-unlock-before "$G10"
sub "chage -d 0 user" "passwd -u bob\nchage -d 0 user"
expect 1 "policy: a script sets a password with 'passwd -u'"
new_case t29-later-post-passwd "$LAB"
sub "dracut -f --regenerate-all\n\n%end" "dracut -f --regenerate-all\n\n%end\n%post\npasswd -l root\n%end"
expect 1 "policy: 'passwd -l root' after 'chage -d 0 root' could change or undo the expiry"
new_case t30-eval-before "$LAB"
sub "chage -d 0 root\n" "eval 'set +e'\nchage -d 0 root\nsystemctl daemon-reload\n"
expect 1 "shell: a script runs 'eval' ('eval set +e'), which the checks can't follow"
new_case t31-source-before "$LAB"
sub "chage -d 0 root\n" "source /tmp/x\nchage -d 0 root\n"
expect 1 "shell: a script runs 'source' ('source /tmp/x'), which the checks can't follow"
new_case t32-trap-before "$LAB"
sub "chage -d 0 root\n" "trap 'chage -d 2026-01-01 root' EXIT\nchage -d 0 root\n"
expect 1 "shell: a script runs 'trap'"
new_case t33-trap-in-guest "$G10"
sub "chage -d 0 user" "trap 'chage -d 2026-01-01 user' EXIT\nchage -d 0 user"
expect 1 "shell: a script runs 'trap'"
new_case t34-command-set-plus-e "$LAB"
sub "chage -d 0 root\n" "command set +e\nchage -d 0 root\ntrue\n"
expect 1 "$UNSET_ROOT"
new_case t35-set-dashdash-e "$LAB"
sub "sees it\nset -euo pipefail" "sees it\nset -- -e"
sub "chage -d 0 root\n" "chage -d 0 root\nsystemctl daemon-reload\n"
expect 1 "$UNSET_ROOT"

# Release detection in third-party repos
APPSTREAM='repo --name="AppStream" --baseurl="https://repo.almalinux.org/almalinux/10/AppStream/x86_64/os/"'
new_case p09-third-party-repos "$LAB"
sub "$APPSTREAM" "$APPSTREAM\nrepo --name=\"elrepo\" --baseurl=\"https://elrepo.org/linux/elrepo/el10/x86_64/\"\nrepo --name=\"epel\" --metalink=\"https://mirrors.fedoraproject.org/metalink?repo=epel-10&arch=x86_64\"\nrepo --name=\"k8s\" --baseurl=\"https://pkgs.k8s.io/core:/stable:/v1.31/rpm/\""
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."
new_case v02-elrepo-wrong-release "$LAB"
sub "$APPSTREAM" "$APPSTREAM\nrepo --name=\"elrepo\" --baseurl=\"https://elrepo.org/linux/elrepo/el9/x86_64/\""
expect 1 "version: header says RHEL10 but repo elrepo is release 9"

# Line endings
new_case c01-crlf "$G10"
sub "text\n" "text$(printf '\r')\n"
expect 1 "FAIL: crlf: the file has CR (Windows) line endings"

# Header URL
new_case u01-inst-ks-differs "$G10"
sub "inst.ks=https://repositories.onezeroone.dev/ks/ozo-almalinux-10-guest-ks.cfg" "inst.ks=https://repositories.onezeroone.dev/ks/other.cfg"
expect 1 "url: the header's inst.ks=https://repositories.onezeroone.dev/ks/other.cfg differs from the header URL"
new_case n10-lab-header-url "$LAB"
sub "# Kickstart for the OZO Linux Lab AlmaLinux VM (Hyper-V Generation 2)\n" "# Kickstart for the OZO Linux Lab AlmaLinux VM (Hyper-V Generation 2)\n# URL         : https://example.com/x.cfg\n"
expect 1 "url: a lab kickstart isn't published, but its header has '# URL         : https://example.com/x.cfg'"
new_case n16-lab-header-web-server "$LAB"
sub "# Kickstart for the OZO Linux Lab AlmaLinux VM (Hyper-V Generation 2)\n" "# Kickstart for the OZO Linux Lab AlmaLinux VM (Hyper-V Generation 2)\n# Boot it with https://repositories.onezeroone.dev/ks/x.cfg\n"
expect 1 "url: a lab kickstart isn't published, but its header has '# Boot it with"

# Lab VM network and disk: the human's literal values; a consistent change everywhere must still fail
new_case n01-lab-ip-everywhere "$LAB"
suball "172.16.1.3" "172.16.1.9"
expect 1 "lab: the header's IP is '172.16.1.9', expected '172.16.1.3'" "lab: network --ip is '172.16.1.9'"
new_case n02-lab-mask-everywhere "$LAB"
suball "255.255.255.0" "255.255.0.0"
expect 1 "lab: network --netmask is '255.255.0.0', expected '255.255.255.0'"
new_case n03-lab-gateway-everywhere "$LAB"
suball "172.16.1.1" "172.16.1.254"
expect 1 "lab: network --gateway is '172.16.1.254', expected '172.16.1.1'"
new_case n04-lab-dns-everywhere "$LAB"
suball "1.1.1.1" "8.8.8.8"
expect 1 "lab: network --nameserver is '8.8.8.8', expected '1.1.1.1'"
new_case n05-lab-grub-line-differs "$LAB"
sub "# Kickstart for the OZO Linux Lab AlmaLinux VM (Hyper-V Generation 2)\n" "# Kickstart for the OZO Linux Lab AlmaLinux VM (Hyper-V Generation 2)\n#   inst.ks=hd:LABEL=X:/ks.cfg ip=172.16.1.5::172.16.1.1:255.255.255.0:::none nameserver=1.1.1.1\n"
expect 1 "lab: a header GRUB line has ip=172.16.1.5::172.16.1.1:255.255.255.0:::none"
new_case n06-lab-disk-everywhere "$LAB"
suball "SCSI LUN 0" "SCSI LUN 1"
expect 1 "lab: the header's Storage is 'SCSI LUN 1 (the OS disk); data disks are left untouched', expected 'SCSI LUN 0" "lab: the header's OS disk is 'SCSI LUN 1, at least 70 GiB"
new_case n07-lab-dhcp "$LAB"
sub "network --bootproto=static" "network --bootproto=dhcp"
expect 1 "lab: network --bootproto is 'dhcp', expected 'static'"
# The $ is kickstart text in the disk cases
# shellcheck disable=SC2016
{
new_case n08-lab-no-ignoredisk "$LAB"
sub 'ignoredisk --only-use=$disk\n' ""
expect 1 "lab: ignoredisk --only-use is '', expected 'sdc' (for data disks before the first disk)"
new_case n09-lab-clearpart-all-drives "$LAB"
sub ' --drives=$disk' ""
expect 1 "lab: clearpart --drives is '', expected 'sdc' (for data disks before the first disk)"
new_case n17-lab-names-a-disk "$LAB"
sub "zerombr\n" "zerombr\nclearpart --all --drives=sda\n"
expect 1 "lab: the ignoredisk, clearpart and part lines (and any --boot-drive) must come only from /tmp/ozo-disk.cfg"
new_case n18-lab-names-a-partition "$LAB"
sub "zerombr\n" "zerombr\npart /data --ondisk=sda --size=100\n"
expect 1 "lab: the ignoredisk, clearpart and part lines (and any --boot-drive) must come only from /tmp/ozo-disk.cfg"
new_case n19-lab-no-include "$LAB"
sub "%include /tmp/ozo-disk.cfg\n" ""
expect 1 "lab: 0 '%include /tmp/ozo-disk.cfg' lines, expected 1"
new_case n20-lab-include-twice "$LAB"
sub "zerombr\n" "zerombr\n%include /tmp/ozo-disk.cfg\n"
expect 1 "lab: 2 '%include /tmp/ozo-disk.cfg' lines, expected 1"
}
new_case n11-lab-renamed "$LAB" x.cfg
suball "172.16.1.3" "172.16.1.9"
expect 1 "lab: no pinned requirements for 'x.cfg', which looks like an OZO Linux Lab file"
new_case n12-lab-renamed-prefix "$LAB" ozo-linux-lab-almalinux-10-vm2.cfg
sub "# Kickstart for the OZO Linux Lab AlmaLinux VM" "# Kickstart for an AlmaLinux VM"
suball "172.16.1.3" "172.16.1.9"
expect 1 "lab: no pinned requirements for 'ozo-linux-lab-almalinux-10-vm2.cfg', which looks like an OZO Linux Lab file"
new_case n13-lab-renamed-header-url "$LAB" x.cfg
sub "# Kickstart for the OZO Linux Lab AlmaLinux VM (Hyper-V Generation 2)" "# Kickstart for an AlmaLinux VM\n# URL         : https://example.com/ozo-linux-lab-x.cfg"
expect 1 "lab: no pinned requirements for 'x.cfg', which looks like an OZO Linux Lab file"

# Lab VM disk guard: run against a fake /sys, sandboxed and unprivileged (g cases)
# The $ is kickstart text, not a shell expansion here
# shellcheck disable=SC2016
GUARD='size=$(cat "$1/size" 2>/dev/null) || size=0'
new_case g01-lab-no-guard "$LAB"
sub "/sys/bus/scsi/devices/*:0:0:0/block/sd*" "/sys/block/sda"
expect 1 "lab: no %pre finds the OS disk in /sys/bus/scsi/devices/ and writes /tmp/ozo-disk.cfg"
new_case g02-lab-guard-threshold-low "$LAB"
sub "-ge 146800640" "-ge 14680064"
expect 1 "lab: the disk guard doesn't stop for a first disk one sector under the minimum (exit 0)"
new_case g03-lab-guard-missing-passes "$LAB"
sub "|| size=0" "|| size=999999999999"
expect 1 "lab: the disk guard doesn't stop for a missing first disk (exit 0)"
new_case g04-lab-guard-stops-good-disk "$LAB"
sub "-ge 146800640" "-ge 156800640"
expect 1 "lab: the disk guard stops for a first disk of the minimum size (exit -9)"
new_case g05-lab-guard-no-erroronfail "$LAB"
sub "%pre --erroronfail" "%pre"
expect 1 "lab: the disk guard %pre (line"
new_case g06-lab-guard-absolute-path "$LAB"
sub "$GUARD" "/usr/bin/id -u > /dev/null
$GUARD"
expect 1 "runs '/usr/bin/id' by its path"
new_case g07-lab-guard-path-in-substitution "$LAB"
# The $ is kickstart text, not a shell expansion here
# shellcheck disable=SC2016
sub "$GUARD" 'test "$(/usr/bin/id -u)" = 0 || true
'"$GUARD"
expect 1 "runs '/usr/bin/id' by its path"
new_case g08-lab-guard-masked-127 "$LAB"
sub "$GUARD" "nosuchcmd || true
$GUARD"
expect 1 "lab: the disk guard uses a command the test doesn't provide ('nosuchcmd') for a first disk of the minimum size, and hides its exit 127"
new_case g09-lab-guard-unknown-command "$LAB"
sub "at SCSI LUN 0.\" >&2 || :\n%end\n\n# System" "at SCSI LUN 0.\" >&2 || :\nid -u\n%end\n\n# System"
expect 1 "lab: the disk guard uses a command the test doesn't provide (exit 127) for a first disk of the minimum size"
new_case g10-lab-guard-waits "$LAB"
sub "while :; do sleep 3600 || tail -f /dev/null; done" "while :; do :; done"
expect 1 "lab: the disk guard didn't finish within 10 s for a missing first disk"
new_case g11-lab-minimum-below-layout "$LAB"
sub "# OS disk     : SCSI LUN 0, at least 70 GiB" "# OS disk     : SCSI LUN 0, at least 60 GiB"
sub "-ge 146800640" "-ge 125829120"
expect 1 "lab: the header's OS disk minimum is 60 GiB (61440 MiB), but the layout needs"
new_case g12-lab-header-os-disk-differs "$LAB"
sub "# OS disk     : SCSI LUN 0, at least 70 GiB" "# OS disk     : /dev/sda, at least 70 GiB"
expect 1 "lab: the header's OS disk is '/dev/sda, at least 70 GiB"
new_case g13-lab-header-os-disk-missing "$LAB"
sub "# OS disk     : SCSI LUN 0, at least 70 GiB" "# OS disk     : SCSI LUN 0"
expect 1 "lab: the header's OS disk is 'SCSI LUN 0"
# Lab VM guard: Hyper-V virtual machines only, with no override; what a refused install shows; and the ISO's SSH public key
# The $ and quotes in these cases are kickstart text
# shellcheck disable=SC2016
{
VM_TEST='if test "$vendor" = "Microsoft Corporation" && test "$product" = "Virtual Machine"; then'
new_case g14-lab-guard-any-computer "$LAB"
sub "$VM_TEST" "if true; then"
expect 1 "lab: the disk guard doesn't stop for a QEMU computer (exit 0)" "doesn't stop for a computer with no SMBIOS strings (exit 0)"
new_case g15-lab-guard-result-ignored "$LAB"
sub "# Determine if a check failed" "reason="
expect 1 "lab: the disk guard doesn't stop for a QEMU computer (exit 0)" "doesn't stop for a missing first disk (exit 0)"
new_case g16-lab-guard-vendor-only "$LAB"
sub ' && test "$product" = "Virtual Machine"; then' "; then"
expect 1 "lab: the disk guard doesn't stop for a Microsoft computer that isn't a virtual machine (exit 0)"
new_case g17-lab-guard-product-only "$LAB"
sub 'if test "$vendor" = "Microsoft Corporation" && test' "if test"
expect 1 "lab: the disk guard doesn't stop for another vendor's 'Virtual Machine' (exit 0)"
new_case g18-lab-guard-vendor-or-product "$LAB"
sub '"Microsoft Corporation" && test' '"Microsoft Corporation" || test'
expect 1 "doesn't stop for a Microsoft computer that isn't a virtual machine (exit 0)" "doesn't stop for another vendor's 'Virtual Machine' (exit 0)"
new_case g19-lab-guard-override "$LAB"
sub "$VM_TEST" "if grep -qw 'ozo.guard=any-vm' /proc/cmdline || { ${VM_TEST#if }"
sub '"Virtual Machine"; then' '"Virtual Machine"; }; then'
expect 1 "lab: the disk guard doesn't stop for a QEMU computer with ozo.guard=any-vm on the boot line (exit 0)"
new_case g20-lab-guard-product-prefix "$LAB"
sub 'test "$product" = "Virtual Machine"; then' 'echo "$product" | grep -q "^Virtual Machine"; then'
expect 1 "lab: the disk guard doesn't stop for a product name that only starts with 'Virtual Machine' (exit 0)"
new_case g21-lab-guard-no-message "$LAB"
sub '        echo "  Nothing was written to any disk."\n' ""
expect 1 "lab: the disk guard doesn't show 'Nothing was written' on console 9 for a missing first disk"
new_case g22-lab-guard-hidden-message "$LAB"
sub "        awk 'BEGIN" "        : 'BEGIN"
expect 1 "lab: the disk guard doesn't show '\\x1b[12;9]' on console 9 for a QEMU computer"
new_case g23-lab-guard-message-on-stderr "$LAB"
sub "    } > /dev/tty9" "    } >&2"
expect 1 "lab: the disk guard doesn't show 'Turn this computer off' on console 9 for a missing first disk"
new_case g24-lab-guard-no-wait "$LAB"
sub "    while :; do sleep 3600 || tail -f /dev/null; done\n" "    exit 1\n"
expect 1 "lab: the disk guard stops for a missing first disk but doesn't wait"
new_case g25-lab-guard-carries-on "$LAB"
sub "    while :; do sleep 3600 || tail -f /dev/null; done\n    exit 1\n" ""
expect 1 "lab: the disk guard doesn't stop for a QEMU computer (exit 0)"
new_case g26-lab-guard-key-not-required "$LAB"
sub "'ozo.rootkey=1' /proc/cmdline" "'ozo.rootkey=2' /proc/cmdline"
expect 1 "lab: the disk guard doesn't stop for ozo.rootkey=1 and no key file (exit 0)" "doesn't stop for ozo.rootkey=1 and an empty key file (exit 0)"
new_case g27-lab-guard-damaged-key-passes "$LAB"
sub 'elif test -s "$keys" &&' 'elif false &&'
expect 1 "lab: the disk guard doesn't stop for ozo.rootkey=1 and a damaged key (exit 0)" "doesn't stop for a damaged key without ozo.rootkey=1 (exit 0)"
new_case g28-lab-guard-one-good-key-enough "$LAB"
sub ' && test "$good" -eq "$(grep -c '"''"' "$keys")"' ''
expect 1 "lab: the disk guard doesn't stop for ozo.rootkey=1, a good key and a damaged one (exit 0)"
new_case g29-lab-guard-refuses-good-keys "$LAB"
sub '"$good" -eq ' '"$good" -gt '
expect 1 "lab: the disk guard stops for ozo.rootkey=1 and two good keys (exit -9)"
new_case g30-lab-guard-flag-prefix "$LAB"
sub "grep -qwF 'ozo.rootkey=1'" "grep -qF 'ozo.rootkey=1'"
expect 1 "lab: the disk guard stops for ozo.rootkey=10 and no key file (exit -9)"
new_case g31-lab-guard-always-talks "$LAB"
sub "# Determine if a check failed" "echo hello > /dev/tty9"
expect 1 "lab: the disk guard shows a message for a first disk of the minimum size, which it lets through"
new_case g32-lab-guard-disk-no-try-again "$LAB"
sub "off, or try again." "off."
expect 1 "lab: the disk guard must say 'or try again' for a wrong disk and nothing else, but gets it wrong for a missing first disk"
new_case g33-lab-guard-hyper-v-try-again "$LAB"
sub 'Hyper-V virtual machine."\naction="Turn this computer off."' 'Hyper-V virtual machine."\naction="Turn this computer off, or try again."'
expect 1 "must say 'or try again' for a wrong disk and nothing else, but gets it wrong for a QEMU computer"
new_case g34-lab-guard-wait-ends-with-sleep "$LAB"
sub "    while :; do sleep 3600 || tail -f /dev/null; done\n" "    while sleep 3600; do :; done\n"
expect 1 "lab: the disk guard doesn't keep waiting, quietly, when sleep fails (exit 1)"
new_case g35-lab-guard-spins "$LAB"
sub " || tail -f /dev/null; done" "; done"
expect 1 "lab: the disk guard doesn't keep waiting, quietly, when sleep fails (exit -9)"
new_case g36-lab-guard-wait-ends-with-tail "$LAB"
sub "    while :; do sleep 3600 || tail -f /dev/null; done\n" "    sleep 3600 || tail -f /dev/null\n"
expect 1 "lab: the disk guard doesn't keep waiting, quietly, when sleep fails (exit"
new_case g37-lab-guard-wc-misses-newline "$LAB"
sub '2>/dev/null | grep -c '"''"')' '2>/dev/null | wc -l)'
sub 'test "$good" -ge 1 && test "$good" -eq "$(grep -c '"''"' "$keys")"' 'test "$good" -eq "$(wc -l < "$keys")"'
expect 1 "doesn't stop for ozo.rootkey=1 and a damaged key with no newline (exit 0)" "doesn't stop for a damaged key with no newline, without ozo.rootkey=1 (exit 0)" "doesn't stop for ozo.rootkey=1, a good key and a damaged one with no newline (exit 0)" "stops for ozo.rootkey=1 and a good key with no newline"
new_case g38-lab-guard-wait-ends-after-good-sleep "$LAB"
sub "while :; do sleep 3600 || tail -f /dev/null; done" "until sleep 3600; do tail -f /dev/null; done"
expect 1 "lab: the disk guard stops for a missing first disk but doesn't wait"
new_case g39-lab-guard-wait-ends-after-9-rounds "$LAB"
sub "    while :; do sleep 3600 ||" '    round=0\n    while test "$round" -lt 9; do round=$((round + 1)); sleep 3600 ||'
expect 1 "lab: the disk guard stops for a missing first disk but doesn't wait"
new_case g40-lab-guard-no-exit "$LAB"
sub "    exit 1\nfi\n# Name" "fi\n# Name"
expect 1 "lab: the disk guard must end with 'exit 1' after its 'while :;' loop"
new_case g41-lab-pre-before-guard "$LAB"
sub "%pre --erroronfail" '%pre\nwipefs -a /dev/sda\n%end\n%pre --erroronfail'
expect 1 "lab: 2 scripts run before the disks are partitioned (%pre (line"
new_case g42-lab-pre-install "$LAB"
sub "%post --interpreter" '%pre-install\nwipefs -a /dev/sdb\n%end\n%post --interpreter'
expect 1 "lab: 2 scripts run before the disks are partitioned (%pre (line"
# The reason line, per kind of refusal (Contesta's A08 and A09), and the SMBIOS strings matched exactly (A06, A07)
new_case g43-lab-guard-no-reason "$LAB"
sub '        echo "  $reason"\n' ""
expect 1 "lab: the disk guard must show the reason 'The first disk (SCSI LUN 0) is missing or smaller than 70 GiB.' for a missing first disk, but shows no known reason"
new_case g44-lab-guard-computer-reason "$LAB"
sub "This computer isn't a Hyper-V virtual machine." "The first disk (SCSI LUN 0) is missing or smaller than 70 GiB."
expect 1 "virtual machine.\" for a QEMU computer, but shows 'The first disk (SCSI LUN 0) is missing or smaller than 70 GiB.'"
new_case g45-lab-guard-disk-reason "$LAB"
sub 'reason="The first disk (SCSI LUN 0) is missing or smaller than 70 GiB."' 'reason="The first disk (SCSI LUN 0) is missing or smaller than 60 GiB."'
expect 1 "smaller than 70 GiB.' for a 10 GiB first disk, but shows no known reason"
new_case g46-lab-guard-missing-key-reason "$LAB"
sub "This ISO should hold an SSH public key, but it's missing." "This ISO's SSH public key is damaged."
expect 1 "for ozo.rootkey=1 and no key file, but shows \"This ISO's SSH public key is damaged.\""
new_case g47-lab-guard-damaged-key-reason "$LAB"
sub "This ISO's SSH public key is damaged." "This ISO should hold an SSH public key, but it's missing."
expect 1 "for a damaged key without ozo.rootkey=1, but shows \"This ISO should hold an SSH public key, but it's missing.\""
new_case g48-lab-guard-vendor-prefix "$LAB"
sub 'test "$vendor" = "Microsoft Corporation" &&' 'echo "$vendor" | grep -q "^Microsoft Corporation" &&'
expect 1 "lab: the disk guard doesn't stop for a vendor name that only starts with 'Microsoft Corporation' (exit 0)"
new_case g49-lab-guard-product-suffix "$LAB"
sub 'test "$product" = "Virtual Machine"; then' 'echo "$product" | grep -q "Virtual Machine$"; then'
expect 1 "lab: the disk guard doesn't stop for a product name that only ends with 'Virtual Machine' (exit 0)"
new_case g50-lab-guard-no-exit-until-loop "$LAB"
sub "    while :; do sleep 3600 || tail -f /dev/null; done\n    exit 1\n" "    until false; do sleep 3600 || tail -f /dev/null; done\n"
expect 1 "lab: the disk guard must end with 'exit 1' after its 'while :;' loop"
# The guard finds the disk at SCSI LUN 0 whatever its name, and names that disk and no other. The old guard read sda; on Hyper-V, LUN 0 was sdc in 1 start of 2 (2026-12-10)
new_case g51-lab-guard-sda-only "$LAB"
sub "/sys/bus/scsi/devices/*:0:0:0/block/sd*" "/sys/bus/scsi/devices/*:0:0:0/block/sda"
expect 1 "lab: the disk guard stops for data disks before the first disk (exit -9)"
new_case g52-lab-guard-old-one "$LAB"
sub "/sys/bus/scsi/devices/*:0:0:0/block/sd*" "/sys/block/sda # /sys/bus/scsi/devices/"
expect 1 "lab: the disk guard stops for data disks before the first disk (exit -9)" "lab: the disk guard doesn't stop for a small first disk and a big data disk named sda (exit 0)" "lab: the disk guard doesn't stop for no first disk but big data disks (exit 0)"
new_case g53-lab-guard-host-0-only "$LAB"
sub "/devices/*:0:0:0/" "/devices/0:0:0:0/"
expect 1 "lab: the disk guard stops for a first disk named sdaa on another host (exit -9)"
new_case g54-lab-guard-any-lun "$LAB"
sub "/devices/*:0:0:0/" "/devices/*:0:0:*/"
expect 1 "lab: the disk guard stops for data disks before the first disk (exit -9)"
new_case g55-lab-guard-any-target "$LAB"
sub "/devices/*:0:0:0/" "/devices/*:0/"
expect 1 "for big disks at LUN 0 of another target or channel, but shows"
new_case g56-lab-guard-counts-dvd "$LAB"
sub "/block/sd*" "/block/*"
expect 1 "lab: the disk guard stops for a DVD drive at LUN 0 of another host (exit -9)"
new_case g57-lab-guard-two-first-disks "$LAB"
sub 'test "$#" -gt 1' 'test "$#" -gt 2'
expect 1 "lab: the disk guard doesn't stop for two first disks (exit 0)" "for two first disks, one of them small, but shows"
new_case g58-lab-guard-names-sda "$LAB"
sub 'disk=${1##*/}' 'disk=sda'
expect 1 "lab: ignoredisk --only-use is 'sda', expected 'sdc' (for data disks before the first disk)" "lab: clearpart --drives is 'sda', expected 'sdaa' (for a first disk named sdaa on another host)"
new_case g59-lab-guard-one-partition-on-sda "$LAB"
sub '--ondisk=$disk --size=2048' '--ondisk=sda --size=2048'
expect 1 "lab: part /boot has --ondisk='sda', expected 'sdc' (for data disks before the first disk)"
new_case g60-lab-guard-writes-before-refusing "$LAB"
sub "# Determine if a check failed" "echo > /tmp/ozo-disk.cfg"
expect 1 "lab: the disk guard writes /tmp/ozo-disk.cfg for a missing first disk, which it must refuse"
new_case g61-lab-guard-many-reason "$LAB"
sub "More than one disk is a first disk (SCSI LUN 0)." "Something else."
expect 1 "lab: the disk guard must show the reason 'More than one disk is a first disk (SCSI LUN 0).' for two first disks, but shows no known reason"
new_case g62-lab-guard-no-disk-file "$LAB"
sub 'cat > /tmp/ozo-disk.cfg' 'cat > /dev/null'
sub "# List the disks" "# /tmp/ozo-disk.cfg\n# List the disks"
expect 1 "lab: no part lines in /tmp/ozo-disk.cfg (for a first disk of the minimum size)"
new_case g63-lab-guard-no-settle "$LAB"
sub "udevadm settle --timeout=30 2>/dev/null || :\n" ""
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard must run 'udevadm settle' before it lists the disks"
new_case g64-lab-guard-settle-late "$LAB"
sub "udevadm settle --timeout=30 2>/dev/null || :\n" ""
sub "keys=/ozo-root-keys.cfg\n# Refuse" "keys=/ozo-root-keys.cfg\nudevadm settle --timeout=30 2>/dev/null || :\n# Refuse"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard must run 'udevadm settle' before it lists the disks"
# udevadm settle as a command, not text (Contesta's audit of D24), and its failure or absence ignored
new_case g65-lab-guard-settle-behind-colon "$LAB"
sub "udevadm settle --timeout=30 2>/dev/null || :\n" ": udevadm settle --timeout=30 2>/dev/null || :\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard must run 'udevadm settle' before it lists the disks"
new_case g66-lab-guard-settle-commented "$LAB"
sub "udevadm settle --timeout=30 2>/dev/null || :\n" "# udevadm settle --timeout=30 2>/dev/null || :\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard must run 'udevadm settle' before it lists the disks"
new_case g67-lab-guard-settle-no-wait "$LAB"
sub "udevadm settle --timeout=30 2>/dev/null || :\n" "udevadm settle --timeout=0 2>/dev/null || :\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard must run 'udevadm settle' before it lists the disks"
new_case g68-lab-guard-settle-failure-stops "$LAB"
sub "udevadm settle --timeout=30 2>/dev/null || :\n" "udevadm settle --timeout=30 2>/dev/null || exit 1\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard must ignore a udevadm that fails and let a good machine through quietly, but exits 1" "lab: the disk guard must ignore no udevadm and let a good machine through quietly, but exits 1"
# udevadm settle at the top level, in the foreground, with no option that ends the wait early (Contesta's audit)
new_case g69-lab-guard-settle-in-if "$LAB"
sub "udevadm settle --timeout=30 2>/dev/null || :\n" "if true; then\n    udevadm settle --timeout=30 2>/dev/null || :\nfi\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard must run 'udevadm settle' before it lists the disks"
new_case g70-lab-guard-settle-in-background "$LAB"
sub "udevadm settle --timeout=30 2>/dev/null || :\n" "udevadm settle --timeout=30 2>/dev/null &\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard must run 'udevadm settle' before it lists the disks"
new_case g71-lab-guard-settle-exit-if-exists-short "$LAB"
sub "udevadm settle --timeout=30 2>/dev/null || :\n" "udevadm settle --timeout=30 -E /dev/sda 2>/dev/null || :\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard must run 'udevadm settle' before it lists the disks"
new_case g72-lab-guard-settle-exit-if-exists-long "$LAB"
sub "udevadm settle --timeout=30 2>/dev/null || :\n" "udevadm settle --timeout=30 --exit-if-exists=/dev/sda 2>/dev/null || :\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard must run 'udevadm settle' before it lists the disks"
# The guard logs the disk it chose, and only once it has named it
new_case g73-lab-guard-no-disk-log "$LAB"
sub "echo \"ozo-guard: The OS disk is /dev/\$disk, at SCSI LUN 0.\" >&2 || :\n" ""
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard doesn't log 'ozo-guard: The OS disk is /dev/sda, ...' on standard error for a first disk of the minimum size"
new_case g74-lab-guard-disk-log-by-name "$LAB"
sub "The OS disk is /dev/\$disk," "The OS disk is /dev/sda,"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard doesn't log 'ozo-guard: The OS disk is /dev/sdc, ...' on standard error for data disks before the first disk"
new_case g75-lab-guard-disk-log-before-checks "$LAB"
sub "keys=/ozo-root-keys.cfg\n# Refuse" "keys=/ozo-root-keys.cfg\necho \"ozo-guard: The OS disk is /dev/\${1##*/}, at SCSI LUN 0.\" >&2 || :\n# Refuse"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard logs 'ozo-guard: The OS disk is ...' for a missing first disk, which it must refuse"
# A log line that can't be written never stops the install, and the disk is logged only once its file is written (Contesta's third audit)
new_case g76-lab-guard-disk-log-failure-stops "$LAB"
sub "at SCSI LUN 0.\" >&2 || :\n%end" "at SCSI LUN 0.\" >&2\n%end"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard must let a good machine through quietly with a full standard error, where its log line can't be written, but exits 1" "lab: the disk guard must let a good machine through quietly with a closed standard error, where its log line can't be written, but exits 1"
new_case g77-lab-guard-disk-log-failure-exits "$LAB"
sub "at SCSI LUN 0.\" >&2 || :\n%end" "at SCSI LUN 0.\" >&2 || exit 1\n%end"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard must let a good machine through quietly with a full standard error, where its log line can't be written, but exits 1"
new_case g78-lab-guard-disk-log-before-file "$LAB"
sub "echo \"ozo-guard: The OS disk is /dev/\$disk, at SCSI LUN 0.\" >&2 || :\n" ""
sub "disk=\${1##*/}\ncat" "disk=\${1##*/}\necho \"ozo-guard: The OS disk is /dev/\$disk, at SCSI LUN 0.\" >&2 || :\ncat"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: lab: the disk guard logs 'ozo-guard: The OS disk is ...' although it couldn't write /tmp/ozo-disk.cfg"
# The %post section that adds the ISO's SSH public key for root

new_case key01-lab-no-key-section "$LAB"
sub "keys=/ozo-root-keys.cfg\n# Determine if the ISO holds a key\n" "keys=/ozo-other.cfg\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: key: 0 %post sections read /ozo-root-keys.cfg, expected 1"
new_case key02-lab-key-in-chroot "$LAB"
sub "%post --nochroot --interp" "%post --interp"
expect 1 "must have --nochroot, --erroronfail and --interpreter=/usr/bin/bash"
new_case key03-lab-key-no-erroronfail "$LAB"
sub "bash --erroronfail --log=/mnt" "bash --log=/mnt"
expect 1 "must have --nochroot, --erroronfail and --interpreter=/usr/bin/bash"
new_case key04-lab-key-overwrites "$LAB"
sub 'cat "$keys" >> ' 'cat "$keys" > '
expect 1 "key: with a key, and one already there, root's authorized_keys is"
new_case key05-lab-key-file-mode "$LAB"
sub "chmod 0600 /mnt/sysroot" "chmod 0644 /mnt/sysroot"
expect 1 "key: with two keys, authorized_keys is 644 and its folder 700, expected 600 and 700"
new_case key06-lab-key-folder-mode "$LAB"
sub "    chmod 0700 /mnt/sysroot/root/.ssh\n" ""
expect 1 "and its folder 755, expected 600 and 700"
new_case key07-lab-key-errors-ignored "$LAB"
sub "set -euo pipefail\nkeys=" "keys="
expect 1 "key: with a damaged key, %post (line"
new_case key08-lab-key-only-first "$LAB"
sub 'cat "$keys" >> ' 'head -n 1 "$keys" >> '
# Since D25 the check that authorized_keys ends with the ISO's keys stops this, before root's password is locked
expect 1 "key: with two keys, %post (line" "exits 1" "key: with two keys, root's password is not locked and expired, expected locked and not expired"
new_case key09-lab-key-required "$LAB"
sub "    echo \"ozo-root-key: none" "    false; echo \"ozo-root-key: none"
expect 1 "key: with no key, %post (line"
new_case key10-lab-key-in-the-file "$LAB"
sub "# System timezone" "# ssh-ed25519 AAAA\n# System timezone"
expect 1 "key: the file holds an SSH public key"
new_case key11-lab-key-before-expiry "$LAB"
sub "chage -d 0 root\n" ""
sub "ozo-root-key: none; this ISO has no SSH public key\"\nfi\n%end\n" "ozo-root-key: none; this ISO has no SSH public key\"\nfi\n%end\n\n%post --interpreter=/usr/bin/bash --erroronfail\nchage -d 0 root\n%end\n"
expect 1 "must come after the %post with 'chage -d 0 root'"
new_case key12-lab-key-no-log "$LAB"
sub " --log=/mnt/sysroot/root/ozo-root-key.log" ""
expect 1 "logs to None, expected --log=/mnt/sysroot/root/ozo-root-key.log"
new_case key13-lab-key-log-in-installer "$LAB"
sub " --log=/mnt/sysroot/root/ozo-root-key.log" " --log=/root/ozo-root-key.log"
expect 1 "logs to '/root/ozo-root-key.log', expected --log=/mnt/sysroot/root/ozo-root-key.log"
new_case key14-lab-key-no-fingerprint "$LAB"
sub 'added for root: $fingerprints"' 'added for root: $fingerprints" > /dev/null'
expect 1 "key: with two keys, %post (line" "logs \"ozo-root-key: root's password is locked and doesn't expire; log in with the key\n\", expected each key's fingerprint"
new_case key15-lab-key-none-not-logged "$LAB"
sub '    echo "ozo-root-key: none; this ISO has no SSH public key"' "    :"
expect 1 "key: with no key, %post (line" "logs '', expected each key's fingerprint, or 'none' for no key"
# With the key, root's password locked and not expired; without it, or after a failure, still expired
new_case key16-lab-unexpire-without-lock "$LAB"
sub "    chroot /mnt/sysroot usermod -p '!' root\n" ""
expect 1 "key: with two keys, root's password is not locked and not expired, expected locked and not expired"
new_case key17-lab-lock-without-unexpire "$LAB"
sub "    chroot /mnt/sysroot chage -d -1 root\n" ""
expect 1 "key: with two keys, root's password is locked and expired, expected locked and not expired"
new_case key18-lab-unexpire-before-lock "$LAB"
sub "    chroot /mnt/sysroot usermod -p '!' root\n    chroot /mnt/sysroot chage -d -1 root\n" "    chroot /mnt/sysroot chage -d -1 root\n    chroot /mnt/sysroot usermod -p '!' root\n"
expect 1 "key: with a lock that fails, root's password is not locked and not expired, expected not locked and expired"
new_case key19-lab-lock-before-key-written "$LAB"
sub "    mkdir -p /mnt/sysroot/root/.ssh\n" "    chroot /mnt/sysroot usermod -p '!' root\n    mkdir -p /mnt/sysroot/root/.ssh\n"
expect 1 "key: with an authorized_keys that can't be written, root's password is locked and expired, expected not locked and expired"
new_case key20-lab-lock-without-key "$LAB"
sub "    echo \"ozo-root-key: none" "    chroot /mnt/sysroot usermod -p '!' root\n    chroot /mnt/sysroot chage -d -1 root\n    echo \"ozo-root-key: none"
expect 1 "key: with no key, root's password is locked and not expired, expected not locked and expired"
new_case key21-lab-other-ageing-in-key-section "$LAB"
sub "    chroot /mnt/sysroot usermod -p '!' root\n" "    chroot /mnt/sysroot usermod -p '!' root\n    chroot /mnt/sysroot chage -M 5 root\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: policy: 'chroot /mnt/sysroot chage -M 5 root' after 'chage -d 0 root' could change or undo the expiry"
new_case key22-lab-lock-in-main-post "$LAB"
sub "dracut -f --regenerate-all\n" "dracut -f --regenerate-all\nusermod -L root\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: policy: 'usermod -L root' after 'chage -d 0 root' could change or undo the expiry"
# The lock removes the hash (usermod -L keeps it, for an unlock to bring back), the un-expiry empties
# the last change (a date depends on the installer's clock, here 1970-01-01), and a key joins no line
new_case key23-lab-lock-keeps-hash "$LAB"
sub "    chroot /mnt/sysroot usermod -p '!' root\n" "    chroot /mnt/sysroot usermod -L root\n"
expect 1 "key: with two keys, root's password is not locked and not expired, expected locked and not expired" "policy: 'chroot /mnt/sysroot usermod -L root' after 'chage -d 0 root' could change or undo the expiry"
new_case key24-lab-unexpire-by-date "$LAB"
sub "    chroot /mnt/sysroot chage -d -1 root\n" "    chroot /mnt/sysroot chage -d \"\$(date +%F)\" root\n"
expect 1 "key: with two keys, root's password is locked and expired, expected locked and not expired" "policy: 'chroot /mnt/sysroot chage -d \$(date +%F) root' after 'chage -d 0 root' could change or undo the expiry"
new_case key25-lab-key-joins-last-line "$LAB"
sub "    if test -s /mnt/sysroot/root/.ssh/authorized_keys && test -n \"\$(tail -c 1 /mnt/sysroot/root/.ssh/authorized_keys)\"; then\n        echo >> /mnt/sysroot/root/.ssh/authorized_keys\n    fi\n" ""
expect 1 "key: with a key, and one already there with no newline, root's authorized_keys is"
# The check that authorized_keys ends with the ISO's keys, and the lock and un-expiry only after it, once each,
# as plain statements of the key branch (Contesta's audit of D25)
new_case key26-lab-key-check-replaced "$LAB"
sub '    test "$(tail -c "$(wc -c < "$keys")" /mnt/sysroot/root/.ssh/authorized_keys)" = "$(cat "$keys")"\n' '    :\n'
expect 1 "key: with two keys appended as only the first, root's password is locked and not expired, expected not locked and expired" "policy: 'chroot /mnt/sysroot chage -d -1 root' after 'chage -d 0 root' could change or undo the expiry"
new_case key27-lab-lock-before-key-check "$LAB"
sub "    chroot /mnt/sysroot usermod -p '!' root\n    chroot /mnt/sysroot chage -d -1 root\n" ""
sub "    # Check that the file now ends" "    chroot /mnt/sysroot usermod -p '!' root\n    chroot /mnt/sysroot chage -d -1 root\n    # Check that the file now ends"
expect 1 "key: with two keys appended as only the first, root's password is locked and not expired, expected not locked and expired" "policy: 'chroot /mnt/sysroot chage -d -1 root' after 'chage -d 0 root' could change or undo the expiry"
new_case key28-lab-unexpire-on-boot-line "$LAB"
sub "# Determine if the ISO holds a key\nif test -s" "if grep -qw ozo.unexpire /proc/cmdline; then chroot /mnt/sysroot chage -d -1 root; fi\n# Determine if the ISO holds a key\nif test -s"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: policy: 'chroot /mnt/sysroot chage -d -1 root' after 'chage -d 0 root' could change or undo the expiry"
new_case key29-lab-unexpire-on-file "$LAB"
sub "# Determine if the ISO holds a key\nif test -s" "test -e /etc/ozo-unexpire && chroot /mnt/sysroot chage -d -1 root\n# Determine if the ISO holds a key\nif test -s"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: policy: 'chroot /mnt/sysroot chage -d -1 root' after 'chage -d 0 root' could change or undo the expiry"
new_case key30-lab-unexpire-in-else "$LAB"
sub "    echo \"ozo-root-key: none" "    grep -qw ozo.unexpire /proc/cmdline && chroot /mnt/sysroot chage -d -1 root\n    echo \"ozo-root-key: none"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: policy: 'chroot /mnt/sysroot chage -d -1 root' after 'chage -d 0 root' could change or undo the expiry"
new_case key31-lab-unexpire-behind-or "$LAB"
sub "    chroot /mnt/sysroot chage -d -1 root\n" "    grep -qw ozo.unexpire /proc/cmdline || chroot /mnt/sysroot chage -d -1 root\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: policy: 'chroot /mnt/sysroot chage -d -1 root' after 'chage -d 0 root' could change or undo the expiry"
# The single un-expiry inside an if of its own, in the key branch: still not a plain statement of that branch
new_case key32-lab-unexpire-in-nested-if "$LAB"
sub "    chroot /mnt/sysroot chage -d -1 root\n" "    if grep -qw ozo.unexpire /proc/cmdline; then chroot /mnt/sysroot chage -d -1 root; fi\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: policy: 'chroot /mnt/sysroot chage -d -1 root' after 'chage -d 0 root' could change or undo the expiry"
new_case key33-lab-unexpire-in-if-true "$LAB"
sub "    chroot /mnt/sysroot chage -d -1 root\n" "    if true; then\n        chroot /mnt/sysroot chage -d -1 root\n    fi\n"
expect 1 "FAIL ozo-linux-lab-almalinux-10-vm.cfg: policy: 'chroot /mnt/sysroot chage -d -1 root' after 'chage -d 0 root' could change or undo the expiry"
}
new_case t36-lab-chage-late "$LAB"
sub "chage -d 0 root\n" ""
sub "dracut -f --regenerate-all\n" "dracut -f --regenerate-all\nchage -d 0 root\n"
expect 1 "policy: 'chage -d 0 root' must come straight after 'set -e' in the first %post, before '"
new_case t37-lab-drop-in-late "$LAB"
sub "chage -d 0 root\n" "chage -d 0 root\ndnf repolist\n"
expect 1 "ssh: the sshd drop-in must come before 'dnf repolist'"
new_case t38-lab-fails-before-chage "$LAB"
sub "chage -d 0 root\n" "false\nchage -d 0 root\n"
expect 1 "policy: 'chage -d 0 root' must come straight after 'set -e' in the first %post, before 'false'"
new_case t39-lab-post-before-chage "$LAB"
sub "%post --interpreter" '%post --erroronfail\nfalse\n%end\n%post --interpreter'
expect 1 "policy: 'chage -d 0 root' must come straight after 'set -e' in the first %post, before %post (line"
# A %post that stops at its first failed command (OZO-Kickstart-Library's cases; e05 is a subshell here)
ERREXIT="several commands but doesn't keep 'set -e' on from the start"
new_case e01-no-set-e "$G10"
sub "set -euo pipefail\n" ""
expect 1 "$ERREXIT"
new_case e02-set-e-too-late "$G10"
sub "set -euo pipefail\n" ""
sub "dnf repolist\n" "set -e\ndnf repolist\n"
expect 1 "$ERREXIT"
new_case e03-set-plus-e "$G10"
sub "dnf repolist\n" "set +e\ndnf repolist\nset -e\n"
expect 1 "$ERREXIT"
new_case e04-second-post "$G10"
sub "chage -d 0 user\n\n%end" "chage -d 0 user\n\n%end\n%post --erroronfail\ntouch /root/a\ntouch /root/b\n%end"
expect 1 "$ERREXIT"
new_case e05-set-e-in-subshell "$G10"
sub "set -euo pipefail\n" "(set -euo pipefail)\n"
expect 1 "$ERREXIT"
new_case e06-lab-no-set-e "$LAB"
sub "sees it\nset -euo pipefail\n" "sees it\n"
expect 1 "$ERREXIT"
new_case p18-lab-guard-sandboxed "$LAB"
# The guard lets a missing disk through if it can write /etc (it runs as root) or find python3 (its PATH isn't minimal)
sub "$GUARD" "if test -w /etc || command -v python3 >/dev/null; then exit 0; fi
$GUARD"
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."

# Lab VM SSH: keys only, root by key only
new_case s01-lab-password-auth "$LAB"
sub "PasswordAuthentication no" "PasswordAuthentication yes"
expect 1 "ssh: the drop-ins set PasswordAuthentication to 'yes'"
new_case s02-lab-challenge-response-alias "$LAB"
sub "KbdInteractiveAuthentication no" "ChallengeResponseAuthentication yes\nKbdInteractiveAuthentication no"
expect 1 "ssh: the drop-ins set KbdInteractiveAuthentication to 'yes'"
new_case s03-lab-match-block "$LAB"
sub "KbdInteractiveAuthentication no\n" "KbdInteractiveAuthentication no\nMatch User root\nPasswordAuthentication yes\n"
expect 1 "ssh: /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf has a Match line"
new_case s04-lab-sed-drop-in "$LAB"
sub "chmod 0600 /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf\n" "chmod 0600 /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf\nsed -i 's/no/yes/' /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf\n"
expect 1 "ssh: 'sed -i s/no/yes/ /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf' changes the SSH server configuration"
new_case s05-lab-printf-drop-in "$LAB"
sub "chage -d 0 root\n" "printf 'PasswordAuthentication yes' > /etc/ssh/sshd_config.d/00-x.conf\nchage -d 0 root\n"
expect 1 "ssh: 'printf PasswordAuthentication yes > /etc/ssh/sshd_config.d/00-x.conf' changes the SSH server configuration"
new_case s06-lab-rootpw-allow-ssh "$LAB"
sub "rootpw --plaintext password" "rootpw --plaintext --allow-ssh password"
expect 1 "ssh: rootpw --allow-ssh lets root log in over SSH with a password"
new_case s07-lab-drop-in-sorts-late "$LAB"
suball "10-ozo-linux-lab.conf" "60-ozo-linux-lab.conf"
expect 1 "ssh: 60-ozo-linux-lab.conf sorts after 50-redhat.conf"
new_case s08-lab-permit-root-yes "$LAB"
sub "PermitRootLogin prohibit-password" "PermitRootLogin yes"
expect 1 "ssh: the drop-ins set PermitRootLogin to 'yes'"
new_case s09-lab-unquoted-heredoc "$LAB"
sub "10-ozo-linux-lab.conf <<'EOF'" "10-ozo-linux-lab.conf <<EOF"
expect 1 "ssh: write /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf with cat > file <<'EOF'"
new_case s10-lab-main-config "$LAB"
sub "cat > /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf" "cat > /etc/ssh/sshd_config"
expect 1 "ssh: no %post writes a /etc/ssh/sshd_config.d/*.conf drop-in"
new_case s11-lab-include "$LAB"
sub "KbdInteractiveAuthentication no\n" "KbdInteractiveAuthentication no\nInclude /etc/ssh/extra.conf\n"
expect 1 "ssh: /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf has a Include line"
new_case s12-lab-python-post-ssh "$LAB"
sub "###############################################################################\n# POST-INSTALLATION" "%post --interpreter=/usr/bin/python3\nopen('/etc/ssh/sshd_config.d/00-x.conf', 'w').write('PasswordAuthentication yes')\n%end\n###############################################################################\n# POST-INSTALLATION"
expect 1 "lab: %post (line"
new_case p15-lab-without-password "$LAB"
sub "PermitRootLogin prohibit-password" "PermitRootLogin without-password"
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."
new_case p16-lab-drop-in-mkdir-chown-restorecon "$LAB"
sub "cat > /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf" "mkdir -p /etc/ssh/sshd_config.d\ncat > /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf"
sub "chmod 0600 /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf\n" "chmod 0600 /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf\nchown root:root /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf\nrestorecon -v /etc/ssh/sshd_config.d/10-ozo-linux-lab.conf\n"
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."

# Updates: every kickstart never reboots; the lab VM applies every update daily (a cases)
new_case s13-empty-passwords "$LAB"
sub "KbdInteractiveAuthentication no\n" "KbdInteractiveAuthentication no\nPermitEmptyPasswords yes\n"
expect 1 "ssh: the drop-ins set PermitEmptyPasswords to 'yes'"
# A file that isn't recognised as a lab file must still use keys only, unless it's a fixture opted in by name
new_case s14-not-lab-not-opted-in "$G10" other.cfg
sub "# URL         : https://repositories.onezeroone.dev/ks/ozo-almalinux-10-guest-ks.cfg" "# URL         : https://repositories.onezeroone.dev/ks/other.cfg"
sub "inst.ks=https://repositories.onezeroone.dev/ks/ozo-almalinux-10-guest-ks.cfg" "inst.ks=https://repositories.onezeroone.dev/ks/other.cfg"
expect 1 "ssh: no %post writes a /etc/ssh/sshd_config.d/*.conf drop-in"
new_case a14-guest-reboot-when-changed "$G10"
sub "systemctl enable dnf-automatic.timer" "sed -i 's/reboot = never/reboot = when-changed/' /etc/dnf/automatic.conf\nsystemctl enable dnf-automatic.timer"
expect 1 "sets dnf-automatic's reboot to 'when-changed'; it must be 'never'"
new_case a01-lab-download-only "$LAB"
sub "systemctl enable dnf-automatic.timer" "systemctl enable dnf-automatic-download.timer"
expect 1 "updates: dnf-automatic-download.timer is enabled, which doesn't apply updates" "updates: nothing enables dnf-automatic.timer"
new_case a02-lab-apply-no "$LAB"
sub "apply_updates = yes" "apply_updates = no"
expect 1 "updates: [commands] apply_updates is 'no', expected 'yes'"
new_case a03-lab-security-only "$LAB"
sub "upgrade_type = default" "upgrade_type = security"
expect 1 "updates: [commands] upgrade_type is 'security', expected 'default'"
new_case a04-lab-reboot-when-needed "$LAB"
sub "reboot = never" "reboot = when-needed"
expect 1 "sets dnf-automatic's reboot to 'when-needed'" "updates: [commands] reboot is 'when-needed', expected 'never'"
new_case a05-lab-reboot-unset "$LAB"
sub "reboot = never\n" ""
expect 1 "updates: [commands] reboot is None, expected 'never'"
new_case a06-lab-sed-config "$LAB"
sub "systemctl enable dnf-automatic.timer\n" "systemctl enable dnf-automatic.timer\nsed -i 's/apply_updates = yes/apply_updates = no/' /etc/dnf/automatic.conf\n"
expect 1 "updates: 'sed -i s/apply_updates = yes/apply_updates = no/ /etc/dnf/automatic.conf' changes dnf-automatic"
new_case a07-lab-rm-config "$LAB"
sub "systemctl enable dnf-automatic.timer\n" "systemctl enable dnf-automatic.timer\nrm -f /etc/dnf/automatic.conf\n"
expect 1 "updates: 'rm -f /etc/dnf/automatic.conf' changes dnf-automatic"
new_case a08-lab-timer-not-enabled "$LAB"
sub "systemctl enable dnf-automatic.timer\n" ""
expect 1 "updates: nothing enables dnf-automatic.timer"
new_case a09-lab-services-disabled "$LAB"
sub 'services --enabled="chronyd,sshd,' 'services --disabled="dnf-automatic.timer" --enabled="chronyd,sshd,'
expect 1 "updates: services --disabled turns off dnf-automatic.timer"
new_case a10-lab-exclude-kernel "$LAB"
sub "debuglevel = 1" "debuglevel = 1\nexclude = kernel*"
expect 1 "updates: [base] exclude keeps some packages from updating"
new_case a11-lab-no-package "$LAB"
sub "dnf-automatic\nhyperv-daemons" "hyperv-daemons"
expect 1 "updates: %packages lacks dnf-automatic"
new_case a12-lab-key-twice "$LAB"
sub "apply_updates = yes\n" "apply_updates = yes\napply_updates = no\n"
expect 1 "updates: /etc/dnf/automatic.conf sets 'apply_updates' twice"
new_case a13-lab-enable-in-if "$LAB"
sub "systemctl enable dnf-automatic.timer\n" "if true; then\n  systemctl enable dnf-automatic.timer\nfi\n"
expect 1 "updates: nothing enables dnf-automatic.timer"
new_case a15-lab-notifyonly-timer "$LAB"
sub "systemctl enable dnf-automatic.timer" "systemctl enable dnf-automatic-notifyonly.timer"
expect 1 "updates: dnf-automatic-notifyonly.timer is enabled, which doesn't apply updates"
new_case a16-lab-excludepkgs "$LAB"
sub "debuglevel = 1" "debuglevel = 1\nexcludepkgs = kernel*"
expect 1 "updates: [base] excludepkgs keeps some packages from updating"
new_case a17-lab-config-twice "$LAB"
sub "systemctl enable dnf-automatic.timer\n" "cat > /etc/dnf/automatic.conf <<'EOF'\n[commands]\napply_updates = no\nEOF\nsystemctl enable dnf-automatic.timer\n"
expect 1 "updates: /etc/dnf/automatic.conf is written 2 times"
new_case a18-lab-config-appended "$LAB"
sub "cat > /etc/dnf/automatic.conf" "cat >> /etc/dnf/automatic.conf"
expect 1 "updates: write /etc/dnf/automatic.conf with cat > file <<'EOF' (quoted delimiter, no >>)"
new_case a19-lab-config-unquoted "$LAB"
sub "cat > /etc/dnf/automatic.conf <<'EOF'" "cat > /etc/dnf/automatic.conf <<EOF"
expect 1 "updates: write /etc/dnf/automatic.conf with cat > file <<'EOF' (quoted delimiter, no >>)"
new_case a20-lab-python-post-timer "$LAB"
sub "###############################################################################\n# POST-INSTALLATION" "%post --interpreter=/usr/bin/python3\nimport subprocess\nsubprocess.run(['systemctl', 'disable', 'dnf-automatic.timer'])\n%end\n###############################################################################\n# POST-INSTALLATION"
expect 1 "lab: %post (line"
new_case p17-lab-services-timer "$LAB"
sub 'services --enabled="chronyd,sshd,' 'services --enabled="chronyd,sshd,dnf-automatic.timer,'
sub "systemctl enable dnf-automatic.timer\n" ""
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."
new_case p12-lab-install-timer "$LAB"
sub "systemctl enable dnf-automatic.timer" "systemctl enable dnf-automatic-install.timer"
expect 0 "SUMMARY: all checks passed for 1 kickstart(s)."

# Guest firmware: a guest installs on BIOS and UEFI alike, through reqpart (f cases)
new_case f01-guest10-no-reqpart "$G10"
sub "reqpart\n" ""
expect 1 "FAIL: firmware: the file has its own partitions but no 'reqpart'"
new_case f02-guest9-no-reqpart "$G9"
sub "reqpart\n" ""
expect 1 "FAIL: firmware: the file has its own partitions but no 'reqpart'"
new_case f03-guest10-fixed-efi "$G10"
sub "reqpart\n" "reqpart\npart /boot/efi --fstype=\"efi\" --ondisk=vda --size=477 --fsoptions=\"umask=0077,shortname=winnt\"\n"
expect 1 "FAIL: firmware: 'part /boot/efi' (fstype efi) works on only one kind of firmware"
new_case f04-guest9-old-uefi-only-layout "$G9"
sub "reqpart\n" "part /boot/efi --fstype=\"efi\" --ondisk=vda --size=477 --fsoptions=\"umask=0077,shortname=winnt\"\n"
expect 1 "FAIL: firmware: the file has its own partitions but no 'reqpart'" "FAIL: firmware: 'part /boot/efi' (fstype efi)"
new_case f05-guest10-fixed-biosboot "$G10"
sub "reqpart\n" "reqpart\npart biosboot --fstype=\"biosboot\" --ondisk=vda --size=1\n"
expect 1 "FAIL: firmware: 'part biosboot' (fstype biosboot) works on only one kind of firmware"
new_case p19-guest10-autopart "$G10"
sub "reqpart\n" ""
sub 'part /boot --fstype="xfs" --ondisk=vda --size=953\n' ""
sub 'part pv.01 --fstype="lvmpv" --ondisk=vda --size=1 --grow\n' ""
sub 'volgroup almalinux --pesize 4096 pv.01\n' "autopart --type=lvm\n"
CASE_SED_LOGVOLS=$(grep -c '^logvol ' "$CASE_FILE")
python3 -I -c '
import sys
path = sys.argv[1]
with open(path, encoding="utf-8") as handle:
    lines = [l for l in handle if not l.startswith("logvol ")]
with open(path, "w", encoding="utf-8", newline="\n") as handle:
    handle.writelines(lines)
' "$CASE_FILE" || exit 2
[ "$CASE_SED_LOGVOLS" -gt 0 ] || { echo "ERROR: case p19: no logvol lines to remove" >&2; exit 2; }
expect 0

# Lab tooling (lab improvements plan): the clock in UTC, MariaDB on localhost, and ZFS's ARC cap and boot loading
new_case l01-lab-rtc-local "$LAB"
sub "timezone Etc/GMT --utc" "timezone Etc/GMT"
expect 1 "FAIL: rtc: the timezone command lacks --utc"
new_case l02-lab-mariadb-no-bind "$LAB"
sub "bind-address=127.0.0.1\n" ""
expect 1 "FAIL: mariadb: mariadb-server is installed, but no cat > /etc/my.cnf.d/*.cnf"
new_case l03-lab-mariadb-every-address "$LAB"
sub "bind-address=127.0.0.1" "bind-address=0.0.0.0"
expect 1 "FAIL: mariadb: mariadb-server is installed, but no cat > /etc/my.cnf.d/*.cnf"
new_case l04-lab-mariadb-unquoted-heredoc "$LAB"
sub "cat > /etc/my.cnf.d/zz-ozo-linux-lab.cnf <<'EOF'" "cat > /etc/my.cnf.d/zz-ozo-linux-lab.cnf <<EOF"
expect 1 "FAIL: mariadb: mariadb-server is installed, but no cat > /etc/my.cnf.d/*.cnf"
new_case l05-lab-zfs-no-arc-cap "$LAB"
sub "options zfs zfs_arc_max=2147483648\n" ""
expect 1 "FAIL: zfs: ZFS is installed, but no cat > /etc/modprobe.d/*.conf"
new_case l06-lab-zfs-arc-zero "$LAB"
sub "zfs_arc_max=2147483648" "zfs_arc_max=0"
expect 1 "FAIL: zfs: ZFS is installed, but no cat > /etc/modprobe.d/*.conf"
new_case l07-lab-zfs-not-loaded-at-boot "$LAB"
sub "before the pools are imported\nzfs\n" "before the pools are imported\n"
expect 1 "FAIL: zfs: ZFS is installed, but no cat > /etc/modules-load.d/*.conf"
new_case l08-lab-zfs-from-packages "$LAB"
sub "dnf -y install zfs\n" "dnf -y install libzfs-extra\n"
sub "virt-install\n%end" "virt-install\nzfs\n%end"
sub "options zfs zfs_arc_max=2147483648\n" ""
expect 1 "FAIL: zfs: ZFS is installed, but no cat > /etc/modprobe.d/*.conf"
# Lab tooling gaps from Contesta's audit (M1-M3, M5) and the pinned downloads (PaulBlart F1)
new_case l09-lab-mariadb-bind-in-client-group "$LAB"
sub "[mysqld]
bind-address=127.0.0.1" "[client]
bind-address=127.0.0.1"
expect 1 "FAIL: mariadb: mariadb-server is installed, but no cat > /etc/my.cnf.d/*.cnf"
new_case l10-lab-mariadb-from-dnf "$LAB"
sub "mariadb-server
" ""
sub "dnf -y install joe screen
" "dnf -y install joe screen mariadb-server
"
sub "bind-address=127.0.0.1
" ""
expect 1 "FAIL: mariadb: mariadb-server is installed, but no cat > /etc/my.cnf.d/*.cnf"
new_case l11-lab-mariadb-later-file-every-address "$LAB"
sub "# OpenZFS from" "cat > /etc/my.cnf.d/zzz-other.cnf <<'EOF'
[mariadb]
bind-address=0.0.0.0
EOF

# OpenZFS from"
expect 1 "FAIL: mariadb: mariadb-server is installed, but no cat > /etc/my.cnf.d/*.cnf" "(got '0.0.0.0')"
new_case l12-lab-zfs-later-file-arc-zero "$LAB"
sub "# Load ZFS at boot" "cat > /etc/modprobe.d/zz-other.conf <<'EOF'
options zfs zfs_arc_max=0
EOF

# Load ZFS at boot"
expect 1 "FAIL: zfs: ZFS is installed, but no cat > /etc/modprobe.d/*.conf" "(got '0';"
new_case l13-lab-zfs-release-from-url "$LAB"
# The $ is the kickstart's text, not this shell's
# shellcheck disable=SC2016
sub 'dnf -y install "$zfs_release"' "dnf -y install https://zfsonlinux.org/epel/zfs-release-3-0.el10.noarch.rpm"
expect 1 "FAIL: pin: 'dnf -y install https://zfsonlinux.org/epel/zfs-release-3-0.el10.noarch.rpm' installs a package from a URL"
# Pinned downloads must stay pinned (Contesta's mutants K19-K27, K30-K32) and the gaps from the rerun
# (K16, K38, K39, K44, K49, K51, K52, K56, K57); the $ in these patterns is the kickstart's text
# shellcheck disable=SC2016
new_case l14-lab-no-hash-check "$LAB"
# shellcheck disable=SC2016
sub 'echo "c2527e7d20aaa64cd77f1f1ca86b34123de6b710ab38e8f6a00206918efbc992  $zfs_release" | sha256sum -c --quiet -\n' ""
# shellcheck disable=SC2016
expect 1 'FAIL: pin: '"'"'dnf -y install $zfs_release'"'"' installs $zfs_release without'
new_case l15-lab-hash-check-or-true "$LAB"
sub "sha256sum -c --quiet -\n" "sha256sum -c --quiet - || true\n"
# shellcheck disable=SC2016
expect 1 'FAIL: pin: '"'"'dnf -y install $zfs_release'"'"' installs $zfs_release without'
new_case l16-lab-hash-check-other-file "$LAB"
# shellcheck disable=SC2016
sub '  $zfs_release" | sha256sum' '  /root/other.rpm" | sha256sum'
# shellcheck disable=SC2016
expect 1 'FAIL: pin: '"'"'dnf -y install $zfs_release'"'"' installs $zfs_release without'
new_case l17-lab-clone-pinned-no-fail "$LAB"
sub "        false\n" "        :\n"
expect 1 "FAIL: pin: clone_pinned doesn't compare 'git rev-parse HEAD'"
new_case l18-lab-clone-pinned-no-compare "$LAB"
python3 -I -c '
import re, sys
path = sys.argv[1]
with open(path, encoding="utf-8") as handle:
    text = handle.read()
new = re.sub(r"    # Determine if the tag points to a different commit\n    if .*?\n    fi\n", "", text, count=1, flags=re.S)
if new == text:
    sys.exit(1)
with open(path, "w", encoding="utf-8", newline="\n") as handle:
    handle.write(new)
' "$CASE_FILE" || { echo "ERROR: case l18: the compare block wasn't found" >&2; exit 2; }
expect 1 "FAIL: pin: clone_pinned doesn't compare 'git rev-parse HEAD'"
new_case l19-lab-plain-git-clone "$LAB"
sub "clone_pinned bats-file v0.4.0 13ad5e2ffcc360281432db3d43a306f7b3667d60\n" "git clone -q --depth 1 --branch v0.4.0 https://github.com/bats-core/bats-file.git /usr/local/lib/bats/bats-file\n"
expect 1 "FAIL: pin: 'git clone -q --depth 1 --branch v0.4.0 https://github.com/bats-core/bats-file.git /usr/local/lib/bats/bats-file' clones outside clone_pinned"
new_case l20-lab-clone-pinned-short-commit "$LAB"
sub "clone_pinned bats-file v0.4.0 13ad5e2ffcc360281432db3d43a306f7b3667d60" "clone_pinned bats-file v0.4.0 13ad5e2"
expect 1 "FAIL: pin: 'clone_pinned bats-file v0.4.0 13ad5e2' isn't a top-level"
new_case l21-lab-no-repo-gpgcheck "$LAB"
sub "dnf config-manager --save --setopt=zfs-kmod.repo_gpgcheck=1\n" ""
expect 1 "FAIL: pin: zfs-kmod is enabled, but no top-level 'dnf config-manager --save --setopt=zfs-kmod.repo_gpgcheck=1'"
new_case l22-lab-repo-gpgcheck-off "$LAB"
sub "zfs-kmod.repo_gpgcheck=1" "zfs-kmod.repo_gpgcheck=0"
expect 1 "FAIL: pin: 'dnf config-manager --save --setopt=zfs-kmod.repo_gpgcheck=0' turns a signature check off" "FAIL: pin: zfs-kmod is enabled, but no top-level"
new_case l23-lab-gpgcheck-off "$LAB"
sub "dnf -y install zfs\n" "dnf config-manager --save --setopt=zfs-kmod.gpgcheck=0\ndnf -y install zfs\n"
expect 1 "FAIL: pin: 'dnf config-manager --save --setopt=zfs-kmod.gpgcheck=0' turns a signature check off"
new_case l24-lab-nogpgcheck "$LAB"
sub "dnf -y install zfs\n" "dnf -y --nogpgcheck install zfs\n"
expect 1 "FAIL: pin: 'dnf -y --nogpgcheck install zfs' turns a signature check off"
new_case l25-lab-localinstall-url "$LAB"
# shellcheck disable=SC2016
sub 'dnf -y install "$zfs_release"' "dnf -y localinstall https://zfsonlinux.org/epel/zfs-release-3-0.el10.noarch.rpm"
expect 1 "FAIL: pin: 'dnf -y localinstall https://zfsonlinux.org/epel/zfs-release-3-0.el10.noarch.rpm' installs a package from a URL"
new_case l26-lab-rpm-url "$LAB"
# shellcheck disable=SC2016
sub 'dnf -y install "$zfs_release"' "rpm -i https://zfsonlinux.org/epel/zfs-release-3-0.el10.noarch.rpm"
expect 1 "FAIL: pin: 'rpm -i https://zfsonlinux.org/epel/zfs-release-3-0.el10.noarch.rpm' installs a package from a URL"
new_case l27-lab-mariadb-other-series "$LAB"
sub "[mysqld]\nbind-address=127.0.0.1" "[mariadb-99.9]\nbind-address=127.0.0.1"
expect 1 "FAIL: mariadb: mariadb-server is installed, but no cat > /etc/my.cnf.d/*.cnf"
new_case l28-lab-mariadb-loose-every-address "$LAB"
sub "# OpenZFS from" "cat > /etc/my.cnf.d/zzz-other.cnf <<'EOF'\n[mysqld]\nloose-bind-address=0.0.0.0\nEOF\n\n# OpenZFS from"
expect 1 "FAIL: mariadb: mariadb-server is installed, but no cat > /etc/my.cnf.d/*.cnf" "(got '0.0.0.0')"
new_case l29-lab-mariadb-conditional-write "$LAB"
sub "cat > /etc/my.cnf.d/zz-ozo-linux-lab.cnf <<'EOF'" "if [ -e /nonexistent ]; then\ncat > /etc/my.cnf.d/zz-ozo-linux-lab.cnf <<'EOF'"
sub "bind-address=127.0.0.1\nEOF\n" "bind-address=127.0.0.1\nEOF\nfi\n"
expect 1 "FAIL: mariadb: mariadb-server is installed, but no cat > /etc/my.cnf.d/*.cnf"
new_case l30-lab-zfs-conditional-arc-cap "$LAB"
sub "cat > /etc/modprobe.d/zfs.conf <<'EOF'" "if [ -e /nonexistent ]; then\ncat > /etc/modprobe.d/zfs.conf <<'EOF'"
sub "zfs_arc_max=2147483648\nEOF\n" "zfs_arc_max=2147483648\nEOF\nfi\n"
expect 1 "FAIL: zfs: ZFS is installed, but no cat > /etc/modprobe.d/*.conf"
new_case l31-lab-mariadb-with-arch "$LAB"
sub "mariadb-server\n" ""
sub "dnf -y install joe screen\n" "dnf -y install joe screen mariadb-server.x86_64\n"
sub "bind-address=127.0.0.1\n" ""
expect 1 "FAIL: mariadb: mariadb-server is installed, but no cat > /etc/my.cnf.d/*.cnf"
new_case l32-lab-zfs-with-arch "$LAB"
sub "dnf -y install zfs\n" "dnf -y install zfs.x86_64\n"
sub "options zfs zfs_arc_max=2147483648\n" ""
expect 1 "FAIL: zfs: ZFS is installed, but no cat > /etc/modprobe.d/*.conf"
new_case l33-lab-zfs-dkms "$LAB"
sub "dnf -y install zfs\n" "dnf -y install zfs-dkms\n"
sub "options zfs zfs_arc_max=2147483648\n" ""
expect 1 "FAIL: zfs: ZFS is installed, but no cat > /etc/modprobe.d/*.conf"
new_case l34-lab-zfs-arc-below-floor "$LAB"
sub "zfs_arc_max=2147483648" "zfs_arc_max=1"
expect 1 "FAIL: zfs: ZFS is installed, but no cat > /etc/modprobe.d/*.conf" "(got '1';"
new_case l35-lab-zfs-arc-on-kernel-line "$LAB"
sub "# Rebuild the initramfs" "grubby --update-kernel=ALL --args=zfs.zfs_arc_max=0\n\n# Rebuild the initramfs"
expect 1 "FAIL: zfs: the kernel command line sets zfs.zfs_arc_max=0"
new_case p22-lab-mariadb-shipped-series "$LAB"
sub "[mysqld]\nbind-address=127.0.0.1" "[mariadb-10.11]\nbind=127.0.0.1"
expect 0
new_case p21-lab-mariadb-bind-in-server-group "$LAB"
sub "[mysqld]
bind-address=127.0.0.1" "[server]
bind_address = 127.0.0.1"
expect 0
# Lab host name (D19): pinned like the network; a consistent change everywhere must still fail
new_case n14-lab-hostname-everywhere "$LAB"
suball "ozo-lab-alma10" "ozo-lab-other"
expect 1 "lab: the header's Hostname is 'ozo-lab-other', expected 'ozo-lab-alma10'" "lab: network --hostname is 'ozo-lab-other', expected 'ozo-lab-alma10'"
new_case n15-lab-no-hostname "$LAB"
sub " --hostname=ozo-lab-alma10" ""
expect 1 "lab: network --hostname is '', expected 'ozo-lab-alma10'"
new_case p20-lab-without-mariadb "$LAB"
sub "mariadb-server\n" ""
sub "bind-address=127.0.0.1\n" ""
expect 0

# Print a blank line before the summary
echo
# Determine if any case failed
if [ "$FAILED" -gt 0 ]; then
    # A case failed; print the summary and exit 1
    echo "SELF-TEST: $FAILED of $((PASSED + FAILED)) case(s) failed."
    exit 1
fi
# All cases passed; print the summary and exit 0
echo "SELF-TEST: all $PASSED case(s) passed."
exit 0
}

# Run main, and exit on the same line, so nothing after it is ever read (ShellCheck: main always exits, so the exit is only a safeguard)
# shellcheck disable=SC2317
{ main "$@"; exit; }
