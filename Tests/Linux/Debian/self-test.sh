#!/bin/sh
# Self-test for run-tests.sh in this folder: checks that the suite catches what it
# claims to catch.
#
# No broken preseed is kept in the repo. Instead, each case copies the real
# preseed into a temporary folder, breaks it with a text substitution,
# runs run-tests.sh on that folder, and checks both the exit code and the
# expected FAIL message. A substitution that doesn't apply (for example
# because the preseed changed) stops the self-test with exit 2, so a case
# can't pass by testing an unbroken file; so does one whose text is found
# more than once (sub only), so it can't break a different line, such as a
# comment, from the one intended.
#
# Cases, by family (one broken copy per check and per branch):
#   baseline   a green run of the real preseed
#   x01-x07    each missing tool (exit 2), an empty folder, and a python3
#              that fails to extract or fails silently, and a self-test that
#              ends early, fails or passes
#   s01-s09    the installer's own parser: comments, backslashes, globs,
#              CRLF and duplicates
#   c01        a setting with an unknown type
#   k01-k02    ShellCheck findings
#   v01-v05    the header's release and mirror/suite
#   h01-h04    HTTPS only
#   n01-n12    a header that names no web server, and the static network
#   r01-r13    the pinned requirements: changes made consistently everywhere
#              (r01-r05), renamed copies of the lab file (r06-r08) and the
#              host name (r09-r13)
#   w01-w44    the password expiry and other ways to set a password
#   d01-d91    the target disk and the guard (d84-d91: the chosen disk logged
#              by name, once, with the tag ozo-guard, only once the installer
#              has been told, and a logger that fails never stopping the
#              install; d74-d83:
#              udevadm settle before the disks are listed, as a command with
#              a timeout whose failure is ignored, at the top level, in the
#              foreground and without -E or --exit-if-exists; d63-d73: the
#              disk at SCSI LUN 0, whatever its name; d22-d25: ways to reach
#              the real /sys, refused; d26-d32: Hyper-V virtual machines
#              only; d33-d35: the message when it refuses an install;
#              d36-d39: a missing SSH public key, and a guard that stops or
#              talks when it shouldn't; d40-d41: 'or try again' for a wrong disk only;
#              d42-d45, d51-d52: a wait that never ends or spins;
#              d46-d50, d53-d54: the answers a refusal takes back;
#              d55-d56: no preseed/early_command; d57-d60: the reason shown;
#              d61-d62: the SMBIOS strings matched exactly)
#   key01-key31  the late_command block that adds the ISO's SSH public key and
#              logs its fingerprint; with it, root's password locked and not
#              expired (key17-key25), no key joined to a line (key26), and
#              the check that authorized_keys ends with the keys, with the
#              lock and un-expiry only after it, once each, unconditional
#              (key27-key31)
#   l01-l17    a guided_size smaller than the logical volumes, one the checks
#              can't read, or one that fills the volume group, so the last
#              volume outgrows its maximum; and a recipe or guided_size too
#              large for the header's minimum disk (l08-l17)
#   ssh01-ssh19  SSH by key only
#   u01-u22    automatic updates
#   fw01-fw04  firewall commands
#   sh01-sh10  shell the checks can't follow, and unchecked files
#   z01-z15    OpenZFS from contrib with DKMS (or zfsutils-linux, also from
#              late_command or with an architecture): headers, contrib, the
#              ARC cap as the last value read and at least 64 MiB, not set on
#              the kernel line, and modprobe.d changed only by the echo writes
#   p01-p21    copies that must still pass
#   f01-f03    discovery: an upper-case extension, a symbolic link, a subfolder
#
# Requirements: the same as run-tests.sh. Run from the repo root, inside the
# WSL distro Debian or any Debian host:
#   sh Tests/Linux/Debian/self-test.sh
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
LAB="$REPO_DIR/Builds/Debian/ozo-linux-lab-debian-13-vm.cfg"

# Create a work directory, removed on exit
WORK_DIR=$(mktemp -d) || exit 2
trap 'rm -rf "$WORK_DIR"' EXIT

# Control variables; count the cases
PASSED=0
FAILED=0
CASE_DIR=""
CASE_FILE=""

# new_case function; start a case with a copy of a preseed (usage: new_case <name> <source> [<file name>])
new_case() {
    CASE_DIR="$WORK_DIR/$1"
    mkdir -p "$CASE_DIR"
    CASE_FILE="$CASE_DIR/${3:-$(basename "$2")}"
    # Copy the preseed with LF line endings, so substitutions match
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

# sub_all function; replace every match of <old> with <new> in the case file, or stop the self-test (usage: sub_all <old> <new>)
sub_all() {
    # Determine if the substitution fails
    if ! python3 -I -c '
import sys
path, old, new = sys.argv[1], sys.argv[2].replace("\\n", "\n"), sys.argv[3].replace("\\n", "\n")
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

# run_shimmed function; run the suite on Builds/Debian with another PATH, and check its exit code and message (usage: run_shimmed <name> <PATH> <exit code> <message>)
run_shimmed() {
    PATH="$2" "$SH" "$RUN_TESTS" "$REPO_DIR/Builds/Debian" > "$WORK_DIR/$1.log" 2>&1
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

# stubbed function; run the whole suite on a small copy of the repo whose self-test.sh is one command, and check the exit code and message (usage: stubbed <name> <command> <exit code> <message>)
stubbed() {
    CASE_DIR="$WORK_DIR/$1"
    mkdir -p "$CASE_DIR/Tests/Linux/Debian" "$CASE_DIR/Builds/Debian"
    cp "$RUN_TESTS" "$TESTS_DIR/pscheck.py" "$CASE_DIR/Tests/Linux/Debian/"
    copy="$CASE_DIR/Builds/Debian/$(basename "$LAB")"
    tr -d '\r' < "$LAB" > "$copy"
    printf '%s\n' "$2" > "$CASE_DIR/Tests/Linux/Debian/self-test.sh"
    sh "$CASE_DIR/Tests/Linux/Debian/run-tests.sh" > "$WORK_DIR/$1.log" 2>&1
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
echo "== self-test of Tests/Linux/Debian/run-tests.sh"

# Baseline: the real preseeds pass
new_case baseline "$LAB"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."

# The suite trusts the self-test only if it exits 0 and says that every case passed
stubbed x05-self-test-ends-early "exit 0" 1 "FAIL self-test.sh: it exited 0 without saying that all its cases passed"
stubbed x06-self-test-fails "echo 'SELF-TEST: all 5 case(s) passed.'; exit 1" 1 "FAIL self-test.sh: the suite doesn't catch everything it should"
stubbed x07-self-test-passes "echo 'SELF-TEST: all 5 case(s) passed.'; exit 0" 0 "SUMMARY: all checks passed for 1"

# A missing tool: each required tool in turn is left off PATH
SH=$(command -v sh)
REAL_PYTHON=$(command -v python3)
# Iterate over the required tools; leave each one out in turn
for missing in debconf-set-selections shellcheck python3; do
    CASE_DIR="$WORK_DIR/x01-missing-$missing"
    mkdir -p "$CASE_DIR/bin"
    # Iterate over the other tools; link each into the case's bin folder
    for tool in dirname debconf-set-selections shellcheck python3; do
        # Determine if this is the tool left out
        if [ "$tool" != "$missing" ]; then
            ln -s "$(command -v "$tool")" "$CASE_DIR/bin/$tool"
        fi
    done
    # Run the suite with only that bin folder on PATH
    run_shimmed "x01-missing-$missing" "$CASE_DIR/bin" 2 "ERROR: '$missing' not found"
done

# A python3 that fails when asked to extract, and one that fails silently when asked to lint
# Iterate over the two failures: (case, subcommand, message)
for spec in "x03-extract-fails:extract:FAIL: could not extract the shell command settings" \
        "x04-lint-fails-silently:lint:FAIL: policy and regression checks failed with no output"; do
    name=${spec%%:*}
    rest=${spec#*:}
    subcommand=${rest%%:*}
    message=${rest#*:}
    CASE_DIR="$WORK_DIR/$name"
    mkdir -p "$CASE_DIR/bin"
    # Write the shim: run-tests.sh calls "python3 -I <pscheck.py> <subcommand> ..."; the $3 and $@ are for the shim
    # shellcheck disable=SC2016
    printf '#!/bin/sh\nif [ "$3" = "%s" ]; then exit 1; fi\nexec "%s" "$@"\n' "$subcommand" "$REAL_PYTHON" > "$CASE_DIR/bin/python3"
    chmod 0755 "$CASE_DIR/bin/python3"
    run_shimmed "$name" "$CASE_DIR/bin:$PATH" 1 "$message"
done

# An empty folder
CASE_DIR="$WORK_DIR/x02-empty"
mkdir -p "$CASE_DIR"
expect 1 "ERROR: no *.cfg files found"

# Release detection
new_case v01-no-header "$LAB"
sub "# Version     : Debian 13 (trixie)\n" ""
expect 1 "version: no '# Version : Debian N (codename)' header line"
new_case v02-suite-mismatch "$LAB"
sub "mirror/suite string trixie" "mirror/suite string bookworm"
expect 1 "version: header says trixie but mirror/suite is 'bookworm'"
new_case v03-wrong-codename "$LAB"
sub "Debian 13 (trixie)" "Debian 13 (bookworm)"
expect 1 "version: header says Debian 13 (bookworm), but Debian 13 is trixie"
new_case v04-no-suite "$LAB"
sub "d-i mirror/suite string trixie\n" ""
expect 1 "version: no mirror/suite setting"
new_case v05-unknown-release "$LAB"
sub "Debian 13 (trixie)" "Debian 15 (duke)"
expect 1 "version: header says Debian 15, which the checks don't know"

# debconf-set-selections
new_case c01-unknown-type "$LAB"
sub "d-i mirror/suite string trixie" "d-i mirror/suite string trixie\nd-i ozo/test strng x"
expect 1 "debconf-set-selections --checkonly: warning: Unknown type strng" "parse: line"

# ShellCheck on the command settings
new_case k01-shellcheck-late "$LAB"
# The $ is preseed text, not a shell expansion, and the final \ is a preseed line continuation
# shellcheck disable=SC2016,SC1003
sub "    set -e; \\" '    set -e; \\n    cd $HOME; \'
expect 1 "FAIL: shellcheck -s sh preseed-late_command.sh"
new_case k02-shellcheck-guard "$LAB"
# The $ is preseed text, not a shell expansion
# shellcheck disable=SC2016
sub 'if test "$size"' 'if test $size'
expect 1 "FAIL: shellcheck -s sh partman-early_command.sh"

# The human's requirements: a change made consistently everywhere still fails
new_case r01-nameserver-everywhere "$LAB"
sub_all "1.1.1.1" "8.8.8.8"
expect 1 "requirements: netcfg/get_nameservers is '8.8.8.8', expected '1.1.1.1'"
new_case r02-address-everywhere "$LAB"
sub_all "172.16.1.4" "172.16.1.9"
expect 1 "requirements: netcfg/get_ipaddress is '172.16.1.9', expected '172.16.1.4'"
new_case r03-mask-everywhere "$LAB"
sub_all "255.255.255.0" "255.255.0.0"
expect 1 "requirements: netcfg/get_netmask is '255.255.0.0', expected '255.255.255.0'"
new_case r04-gateway-everywhere "$LAB"
sub_all "172.16.1.1 " "172.16.1.254 "
sub "get_gateway string 172.16.1.1\n" "get_gateway string 172.16.1.254\n"
expect 1 "requirements: netcfg/get_gateway is '172.16.1.254', expected '172.16.1.1'"
new_case r05-disk-everywhere "$LAB"
sub_all "SCSI LUN 0" "SCSI LUN 1"
expect 1 "disk: header 'OS disk' is 'SCSI LUN 1, at least 36 GiB"
new_case r06-renamed-lab-header-line "$LAB" other.cfg
expect 1 "requirements: no pinned requirements for 'other.cfg', which looks like an OZO Linux Lab file"
new_case r07-renamed-lab-header-url "$LAB" other.cfg
sub "# Preseed for the OZO Linux Lab Debian VM (Hyper-V Generation 2)" "# Preseed for a Debian VM\n# URL         : https://example.com/ozo-linux-lab-x.cfg"
expect 1 "requirements: no pinned requirements for 'other.cfg', which looks like an OZO Linux Lab file"
new_case r08-renamed-lab-file-name "$LAB" ozo-linux-lab-debian-13-vm2.cfg
sub "# Preseed for the OZO Linux Lab Debian VM" "# Preseed for a Debian VM"
expect 1 "requirements: no pinned requirements for 'ozo-linux-lab-debian-13-vm2.cfg', which looks like an OZO Linux Lab file"

# Shell the checks can't follow: they fail closed
new_case sh01-eval "$LAB"
sub "in-target chage -d 0 root" "eval true; in-target chage -d 0 root"
expect 1 "shell: preseed/late_command runs 'eval', which the checks can't follow"
new_case sh02-case "$LAB"
sub "in-target chage -d 0 root" "case x in x) true ;; esac; in-target chage -d 0 root"
expect 1 "shell: preseed/late_command has 'case', which the checks can't analyse" "policy: preseed/late_command can't be analysed"
new_case sh03-function "$LAB"
sub "in-target chage -d 0 root" "f() { true; }; f; in-target chage -d 0 root"
expect 1 "shell: preseed/late_command has a function definition"
new_case sh04-here-document "$LAB"
sub "in-target chage -d 0 root" "cat <<EOF; in-target chage -d 0 root"
expect 1 "shell: preseed/late_command has a here-document"
new_case sh05-variable-file-name "$LAB"
sub "in-target chage -d 0 root" "f=/tmp/x; echo x > \"\$f\"; in-target chage -d 0 root"
expect 1 "shell: preseed/late_command redirects '>' to '\$f', a file name the checks can't work out"
new_case sh06-trap "$LAB"
sub "in-target chage -d 0 root" "trap 'in-target chage -d 2026-01-01 root' EXIT; in-target chage -d 0 root"
expect 1 "shell: preseed/late_command runs 'trap', which the checks can't follow"
new_case sh07-command-eval "$LAB"
sub "in-target chage -d 0 root" "command eval true; in-target chage -d 0 root"
expect 1 "shell: preseed/late_command runs 'eval', which the checks can't follow"
new_case sh08-preseed-include "$LAB"
sub "d-i mirror/suite string trixie" "d-i mirror/suite string trixie\nd-i preseed/include string extra.cfg"
expect 1 "shell: preseed/include loads files or scripts the checks never see"
new_case sh09-include-command "$LAB"
sub "d-i mirror/suite string trixie" "d-i mirror/suite string trixie\nd-i preseed/include_command string echo extra.cfg"
expect 1 "shell: preseed/include_command loads files or scripts the checks never see"
new_case sh10-preseed-run "$LAB"
sub "d-i mirror/suite string trixie" "d-i mirror/suite string trixie\nd-i preseed/run string extra.sh"
expect 1 "shell: preseed/run loads files or scripts the checks never see"

# Syntax the installer's parser reads differently
new_case s01-indented-comment "$LAB"
sub "d-i mirror/country string manual" "    # an indented comment\nd-i mirror/country string manual"
expect 1 "is an indented comment, which the installer reads as a setting"
new_case s02-blank-in-continuation "$LAB"
sub "    set -e; \\" "    set -e; \\\n"
expect 1 "is blank or a comment, which the two parsers join differently"
new_case s03-comment-in-continuation "$LAB"
sub "    set -e; \\" "    set -e; \\\n# a comment"
expect 1 "is blank or a comment, which the two parsers join differently"
new_case s04-stray-backslash "$LAB"
sub "sed -i 's/^ -nobackups/-nobackups/'" "sed -i 's/^\\ -nobackups/-nobackups/'"
expect 1 "has a backslash that isn't at the end of the line"
new_case s05-glob "$LAB"
sub "chmod 0600 /target/etc/ssh/sshd_config.d/10-ozo-linux-lab.conf" "chmod 0600 /target/etc/ssh/sshd_config.d/*.conf"
expect 1 "which the installer's parser expands as file names"
new_case s06-duplicate "$LAB"
sub "d-i mirror/country string manual" "d-i mirror/country string manual\nd-i mirror/country string US"
expect 1 "duplicate: mirror/country is set on line"
new_case s07-crlf "$LAB"
CR=$(printf '\r')
sub "d-i mirror/country string manual" "d-i mirror/country string manual$CR"
expect 1 "syntax: the file has CRLF line endings"
new_case s08-space-after-backslash "$LAB"
sub "    set -e; \\" "    set -e; \\ "
expect 1 "has spaces after its final backslash"
new_case s09-backslash-at-eof "$LAB"
sub "ozo-root-key.log; \\\n    fi" "ozo-root-key.log; \\\n    fi; \\"
expect 1 "ends with a backslash at the end of the file"

# Policy: the password expiry
POLICY_ROOT="policy: account 'root' has a password but preseed/late_command has no top-level 'in-target chage -d 0 root'"
new_case w01-no-chage "$LAB"
sub "; \\\n    in-target chage -d 0 root" ""
expect 1 "$POLICY_ROOT"
new_case w02-chage-in-installer "$LAB"
sub "in-target chage -d 0 root" "chage -d 0 root"
expect 1 "$POLICY_ROOT"
new_case w03-chage-or-true "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 root || true"
expect 1 "policy: 'in-target chage -d 0 root' is nested in a compound command or joined with &&, || or |"
new_case w04-chage-in-if "$LAB"
sub "in-target chage -d 0 root" "if false; then in-target chage -d 0 root; fi"
expect 1 "policy: 'in-target chage -d 0 root' is nested"
new_case w05-chage-in-subshell "$LAB"
sub "in-target chage -d 0 root" "( in-target chage -d 0 root ) || true"
expect 1 "policy: 'in-target chage -d 0 root' is nested"
new_case w06-chage-quoted "$LAB"
sub "in-target chage -d 0 root" "echo 'in-target chage -d 0 root'"
expect 1 "$POLICY_ROOT"
new_case w07-no-set-e-not-last "$LAB"
sub "    set -e; \\\n" ""
sub "in-target chage -d 0 root" "in-target chage -d 0 root; in-target true"
expect 1 "policy: 'in-target chage -d 0 root' isn't the last command and 'set -e' isn't in effect before it"
new_case w08-set-plus-e "$LAB"
sub "in-target chage -d 0 root" "set +e; in-target chage -d 0 root; in-target true"
expect 1 "policy: 'in-target chage -d 0 root' isn't the last command and 'set -e' isn't in effect before it"
new_case w09-wrong-account "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 roots"
expect 1 "$POLICY_ROOT"
new_case w10-user-no-chage "$LAB"
sub "d-i passwd/make-user boolean false" "d-i passwd/make-user boolean true\nd-i passwd/username string bob\nd-i passwd/user-fullname string Bob\nd-i passwd/user-password password password\nd-i passwd/user-password-again password password"
expect 1 "policy: account 'bob' has a password"
new_case w11-crypted-no-chage "$LAB"
sub "d-i passwd/root-password password password\nd-i passwd/root-password-again password password" "d-i passwd/root-password-crypted password x"
sub "; \\\n    in-target chage -d 0 root" ""
expect 1 "$POLICY_ROOT"
new_case w12-password-mismatch "$LAB"
sub "passwd/root-password-again password password" "passwd/root-password-again password pasword"
expect 1 "policy: passwd/root-password and passwd/root-password-again differ"
new_case w13-chpasswd "$LAB"
sub "in-target chage -d 0 root" "echo root:x | in-target chpasswd; in-target chage -d 0 root"
expect 1 "policy: preseed/late_command sets a password with 'chpasswd'"
new_case w14-usermod-p "$LAB"
sub "in-target chage -d 0 root" "in-target usermod -p x root; in-target chage -d 0 root"
expect 1 "policy: preseed/late_command sets a password with 'usermod -p'"
new_case w15-passwd-stdin "$LAB"
sub "in-target chage -d 0 root" "echo x | in-target passwd --stdin root; in-target chage -d 0 root"
expect 1 "policy: preseed/late_command sets a password with 'passwd --stdin'"
new_case w16-useradd-p "$LAB"
sub "in-target chage -d 0 root" "in-target useradd -p x bob; in-target chage -d 0 root"
expect 1 "policy: preseed/late_command sets a password with 'useradd -p'"
new_case w17-comment-hides-chage "$LAB"
sub "in-target chage -d 0 root" "true # ; in-target chage -d 0 root"
expect 1 "$POLICY_ROOT"
new_case w18-exit-before-chage "$LAB"
sub "in-target chage -d 0 root" "test -d /target && exit 0; in-target chage -d 0 root"
expect 1 "policy: 'exit 0' comes before 'in-target chage -d 0 root' and could end preseed/late_command before it"
new_case w19-set-plus-e-in-group "$LAB"
sub "in-target chage -d 0 root" "{ set +e; }; in-target chage -d 0 root; in-target true"
expect 1 "policy: 'in-target chage -d 0 root' isn't the last command and 'set -e' isn't in effect before it"
new_case w20-substitution-then-set-plus-e "$LAB"
# The $ and quotes are preseed text, not shell expansions
# shellcheck disable=SC2016
sub "in-target chage -d 0 root" 'x=$(date); set +e; echo "$x"; in-target chage -d 0 root; in-target true'
expect 1 "policy: 'in-target chage -d 0 root' isn't the last command and 'set -e' isn't in effect before it"
new_case w21-chage-in-if-after-substitution "$LAB"
# shellcheck disable=SC2016
sub "in-target chage -d 0 root" 'if false; then x=$(date); echo "$x"; in-target chage -d 0 root; fi'
expect 1 "policy: 'in-target chage -d 0 root' is nested"
new_case w22-passwd-d-after "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; in-target passwd -d root"
expect 1 "policy: 'in-target passwd -d root' runs after 'in-target chage -d 0 root'" "policy: preseed/late_command sets a password with 'passwd -d'"
new_case w23-chage-reset-after "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; in-target chage -d 2026-01-01 root"
expect 1 "policy: 'in-target chage -d 2026-01-01 root' runs after 'in-target chage -d 0 root'"
new_case w24-full-path-chpasswd-after "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; echo root:x | in-target /usr/sbin/chpasswd"
expect 1 "policy: 'in-target /usr/sbin/chpasswd' runs after 'in-target chage -d 0 root'" "policy: preseed/late_command sets a password with 'chpasswd'"
new_case w25-usermod-attached-p "$LAB"
sub "in-target chage -d 0 root" "in-target usermod -px root; in-target chage -d 0 root"
expect 1 "policy: preseed/late_command sets a password with 'usermod -px'"
new_case w26-set-plus-o-errexit "$LAB"
sub "in-target chage -d 0 root" "set +o errexit; in-target chage -d 0 root; in-target true"
expect 1 "policy: 'in-target chage -d 0 root' isn't the last command and 'set -e' isn't in effect before it"
new_case w27-user-password-mismatch "$LAB"
sub "d-i passwd/make-user boolean false" "d-i passwd/make-user boolean true\nd-i passwd/username string bob\nd-i passwd/user-fullname string Bob\nd-i passwd/user-password password password\nd-i passwd/user-password-again password pasword"
expect 1 "policy: passwd/user-password and passwd/user-password-again differ"
new_case w28-no-again "$LAB"
sub "d-i passwd/root-password-again password password\n" ""
expect 1 "policy: passwd/root-password and passwd/root-password-again differ"
new_case w29-passwd-in-script-after "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; in-target sh -c 'passwd -l root'"
expect 1 "policy: 'in-target sh -c passwd -l root' runs after 'in-target chage -d 0 root'"
new_case w30-exec-before-chage "$LAB"
sub "in-target chage -d 0 root" "test -d /target || exec true; in-target chage -d 0 root"
expect 1 "policy: 'exec true' comes before 'in-target chage -d 0 root' and could end preseed/late_command before it"
new_case w31-return-before-chage "$LAB"
sub "in-target chage -d 0 root" "test -d /target || return 0; in-target chage -d 0 root"
expect 1 "policy: 'return 0' comes before 'in-target chage -d 0 root' and could end preseed/late_command before it"
new_case w32-chgpasswd-after "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; echo g:x | in-target chgpasswd"
expect 1 "policy: 'in-target chgpasswd' runs after 'in-target chage -d 0 root'"
new_case w33-newusers-after "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; in-target newusers /tmp/users"
expect 1 "policy: 'in-target newusers /tmp/users' runs after 'in-target chage -d 0 root'" "policy: preseed/late_command sets a password with 'newusers'"
new_case w34-usermod-unlock-after "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; in-target usermod -U root"
expect 1 "policy: 'in-target usermod -U root' runs after 'in-target chage -d 0 root'" "policy: preseed/late_command sets a password with 'usermod -U'"
new_case w35-usermod-unlock-before "$LAB"
sub "in-target chage -d 0 root" "in-target usermod -U root; in-target chage -d 0 root"
expect 1 "policy: preseed/late_command sets a password with 'usermod -U'"
new_case w36-passwd-unlock-before "$LAB"
sub "in-target chage -d 0 root" "in-target passwd -u root; in-target chage -d 0 root"
expect 1 "policy: preseed/late_command sets a password with 'passwd -u'"
new_case w37-useradd-password-equals "$LAB"
sub "in-target chage -d 0 root" "in-target useradd --password=x bob; in-target chage -d 0 root"
expect 1 "policy: preseed/late_command sets a password with 'useradd --password=x'"
new_case w38-xargs-chage-after "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; echo root | in-target xargs chage -d 2026-01-01"
expect 1 "policy: 'in-target xargs chage -d 2026-01-01' runs after 'in-target chage -d 0 root'"
new_case w39-timeout-chage-after "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; in-target timeout 5 chage -d 2026-01-01 root"
expect 1 "policy: 'in-target timeout 5 chage -d 2026-01-01 root' runs after 'in-target chage -d 0 root'"
new_case w40-setsid-usermod-after "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; in-target setsid usermod -L root"
expect 1 "policy: 'in-target setsid usermod -L root' runs after 'in-target chage -d 0 root'"
new_case w41-runuser-chage-after "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; in-target runuser -u root -- chage -d 2026-01-01 root"
expect 1 "policy: 'in-target runuser -u root -- chage -d 2026-01-01 root' runs after 'in-target chage -d 0 root'"
new_case w42-command-set-plus-e "$LAB"
sub "in-target chage -d 0 root" "command set +e; in-target chage -d 0 root; in-target true"
expect 1 "policy: 'in-target chage -d 0 root' isn't the last command and 'set -e' isn't in effect before it"
new_case w43-set-dashdash-e "$LAB"
sub "    set -e; \\" "    set -- -e; \\"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; in-target true"
expect 1 "policy: 'in-target chage -d 0 root' isn't the last command and 'set -e' isn't in effect before it"

# HTTPS
new_case h01-http-mirror "$LAB"
sub "mirror/protocol string https" "mirror/protocol string http"
expect 1 "https: mirror/protocol is 'http', not 'https'"
new_case h02-http-repository "$LAB"
sub "d-i apt-setup/cdrom/set-first boolean false" "d-i apt-setup/cdrom/set-first boolean false\nd-i apt-setup/local0/repository string http://example.org/debian trixie main"
expect 1 "https: apt-setup/local0/repository"
new_case h03-no-https-host "$LAB"
sub "d-i mirror/https/hostname string deb.debian.org\n" ""
expect 1 "https: mirror/protocol is https but mirror/https/hostname is not set"
new_case h04-ftp-value "$LAB"
sub "d-i mirror/https/proxy string" "d-i mirror/https/proxy string ftp://example.org"
expect 1 "https: mirror/https/proxy (line"

# Network: the header and the static values
new_case n01-header-url "$LAB"
sub "# Preseed for the OZO Linux Lab Debian VM (Hyper-V Generation 2)\n" "# Preseed for the OZO Linux Lab Debian VM (Hyper-V Generation 2)\n# URL         : https://example.com/x.cfg\n"
expect 1 "network: the preseed isn't published, but its header has '# URL         : https://example.com/x.cfg'"
new_case n02-header-boot-line "$LAB"
sub "# Preseed for the OZO Linux Lab Debian VM (Hyper-V Generation 2)\n" "# Preseed for the OZO Linux Lab Debian VM (Hyper-V Generation 2)\n#   auto=true priority=critical url=https://example.com/x.cfg\n"
expect 1 "network: the preseed isn't published, but its header has '#   auto=true"
new_case n03-header-web-server "$LAB"
sub "# Preseed for the OZO Linux Lab Debian VM (Hyper-V Generation 2)\n" "# Preseed for the OZO Linux Lab Debian VM (Hyper-V Generation 2)\n# See https://repositories.onezeroone.dev/preseed/\n"
expect 1 "network: the preseed isn't published, but its header has '# See https://repositories"
new_case n06-gateway-outside "$LAB"
sub "d-i netcfg/get_gateway string 172.16.1.1" "d-i netcfg/get_gateway string 172.16.2.1"
expect 1 "network: gateway 172.16.2.1 is outside 172.16.1.0/24"
new_case n07-header-ip-differs "$LAB"
sub "# IP          : 172.16.1.4" "# IP          : 172.16.1.3"
expect 1 "network: header IP is '172.16.1.3"
new_case n08-no-confirm-static "$LAB"
sub "d-i netcfg/confirm_static boolean true\n" ""
expect 1 "network: netcfg/disable_autoconfig is true but netcfg/confirm_static isn't true"
new_case n09-no-nameserver "$LAB"
sub "d-i netcfg/get_nameservers string 1.1.1.1\n" ""
expect 1 "network: netcfg/disable_autoconfig is true but netcfg/get_nameservers is not set"
new_case n10-bad-address "$LAB"
sub "d-i netcfg/get_ipaddress string 172.16.1.4" "d-i netcfg/get_ipaddress string 172.16.1.400"
expect 1 "network: bad static address setting"
new_case n11-header-gateway-differs "$LAB"
sub "# GATEWAY     : 172.16.1.1" "# GATEWAY     : 172.16.1.2"
expect 1 "network: header GATEWAY is '172.16.1.2"
new_case n12-header-nameserver-differs "$LAB"
sub "# NAMESERVER  : 1.1.1.1" "# NAMESERVER  : 9.9.9.9"
expect 1 "network: header NAMESERVER is '9.9.9.9' but netcfg/get_nameservers is '1.1.1.1'"

# Disk target and guard
new_case d01-names-a-disk "$LAB"
sub "d-i partman-auto/method string lvm\n" "d-i partman-auto/method string lvm\nd-i partman-auto/disk string /dev/sda\n"
expect 1 "disk: partman-auto/disk is '/dev/sda', expected no such setting"
new_case d02-names-a-boot-disk "$LAB"
sub "d-i partman-auto/method string lvm\n" "d-i partman-auto/method string lvm\nd-i grub-installer/bootdev string default\n"
expect 1 "disk: grub-installer/bootdev is 'default', expected no such setting"
# The $ is preseed text in the disk cases
# shellcheck disable=SC2016
{
new_case d03-bootdev-differs "$LAB"
sub "for question in partman-auto/disk grub-installer/bootdev; do" "for question in partman-auto/disk; do"
expect 1 "disk: the guard in partman/early_command sets grub-installer/bootdev to 'None' for data disks before the first disk, expected '/dev/sdc'"
new_case d04-no-guard "$LAB"
sub "/sys/bus/scsi/devices 2" "/sys/block 2"
sub "/sys/bus/scsi/devices/" "/sys/block/"
expect 1 "disk: partman/early_command doesn't look in /sys/bus/scsi/devices for the OS disk"
new_case d63-guard-sda-only "$LAB"
sub "grep '^sd')" "grep '^sda$')"
expect 1 "disk: the guard in partman/early_command stops for data disks before the first disk (exit -9"
new_case d64-guard-old-one "$LAB"
sub '    size=$(cat "/sys/block/$1/size"' '    set -- sda; size=$(cat "/sys/block/$1/size"'
expect 1 "stops for data disks before the first disk (exit -9" "doesn't stop for a small first disk and a big data disk named sda (exit 0" "doesn't stop for no first disk but big data disks (exit 0"
new_case d65-guard-host-0-only "$LAB"
sub "':0:0:0$'" "'^0:0:0:0$'"
expect 1 "disk: the guard in partman/early_command stops for a first disk named sdaa on another host (exit -9"
new_case d66-guard-any-lun "$LAB"
sub "':0:0:0$'" "':0:0:'"
expect 1 "disk: the guard in partman/early_command stops for data disks before the first disk (exit -9"
new_case d67-guard-any-target "$LAB"
sub "':0:0:0$'" "':0$'"
expect 1 "for big disks at LUN 0 of another target or channel, but shows"
new_case d68-guard-counts-dvd "$LAB"
sub "grep '^sd')" "grep '^s')"
expect 1 "disk: the guard in partman/early_command stops for a DVD drive at LUN 0 of another host (exit -9"
new_case d69-guard-two-first-disks "$LAB"
sub 'test "$#" -gt 1' 'test "$#" -gt 2'
expect 1 "doesn't stop for two first disks (exit 0" "for two first disks, one of them small, but shows"
new_case d70-guard-names-sda "$LAB"
sub 'debconf-set "$question" "/dev/$1"' 'debconf-set "$question" "/dev/sda"'
expect 1 "disk: the guard in partman/early_command sets partman-auto/disk to '/dev/sda' for data disks before the first disk, expected '/dev/sdc'" "sets grub-installer/bootdev to '/dev/sda'"
new_case d71-guard-names-none "$LAB"
sub 'debconf-set "$question" "/dev/$1" ||' ': ||'
expect 1 "sets partman-auto/disk to 'None' for data disks before the first disk, expected '/dev/sdc'"
new_case d72-guard-ignores-failed-choice "$LAB"
sub "reason=\"The installer couldn't be told which disk to use.\"" ":"
expect 1 "disk: the guard in partman/early_command must stop, and say why, if debconf-set fails (exit 0)"
new_case d73-guard-many-reason "$LAB"
sub "More than one disk is a first disk (SCSI LUN 0)." "Something else."
expect 1 "must show the reason 'More than one disk is a first disk (SCSI LUN 0).' for two first disks, but shows no known reason"
new_case d74-guard-no-settle "$LAB"
sub "    udevadm settle --timeout=30 2>/dev/null || :; \\\n" ""
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the disk guard must run 'udevadm settle' before it lists the disks"
new_case d75-guard-settle-late "$LAB"
sub "    udevadm settle --timeout=30 2>/dev/null || :; \\\n" ""
sub "|| size=0; \\\n" "|| size=0; \\\n    udevadm settle --timeout=30 2>/dev/null || :; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the disk guard must run 'udevadm settle' before it lists the disks"
# udevadm settle as a command, not text (Contesta's audit of D24), and its failure or absence ignored
new_case d76-guard-settle-behind-colon "$LAB"
sub "    udevadm settle --timeout=30 2>/dev/null || :; \\\n" "    : udevadm settle --timeout=30 2>/dev/null || :; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the disk guard must run 'udevadm settle' before it lists the disks"
new_case d77-guard-settle-commented "$LAB"
sub "    udevadm settle --timeout=30 2>/dev/null || :; \\\n" "    # udevadm settle --timeout=30 2>/dev/null || :; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the disk guard must run 'udevadm settle' before it lists the disks"
new_case d78-guard-settle-no-wait "$LAB"
sub "    udevadm settle --timeout=30 2>/dev/null || :; \\\n" "    udevadm settle --timeout=0 2>/dev/null || :; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the disk guard must run 'udevadm settle' before it lists the disks"
new_case d79-guard-settle-failure-stops "$LAB"
sub "    udevadm settle --timeout=30 2>/dev/null || :; \\\n" "    udevadm settle --timeout=30 2>/dev/null || exit 1; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the guard in partman/early_command must ignore a udevadm that fails and let a good machine through quietly to /dev/sda, but exits 1" "must ignore no udevadm and let a good machine through quietly to /dev/sda, but exits 1"
# udevadm settle at the top level, in the foreground, with no option that ends the wait early (Contesta's audit)
new_case d80-guard-settle-in-if "$LAB"
sub "    udevadm settle --timeout=30 2>/dev/null || :; \\\n" "    if true; then udevadm settle --timeout=30 2>/dev/null || :; fi; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the disk guard must run 'udevadm settle' before it lists the disks"
new_case d81-guard-settle-in-background "$LAB"
sub "    udevadm settle --timeout=30 2>/dev/null || :; \\\n" "    udevadm settle --timeout=30 2>/dev/null & \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the disk guard must run 'udevadm settle' before it lists the disks"
new_case d82-guard-settle-exit-if-exists-short "$LAB"
sub "    udevadm settle --timeout=30 2>/dev/null || :; \\\n" "    udevadm settle --timeout=30 -E /dev/sda 2>/dev/null || :; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the disk guard must run 'udevadm settle' before it lists the disks"
new_case d83-guard-settle-exit-if-exists-long "$LAB"
sub "    udevadm settle --timeout=30 2>/dev/null || :; \\\n" "    udevadm settle --timeout=30 --exit-if-exists=/dev/sda 2>/dev/null || :; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the disk guard must run 'udevadm settle' before it lists the disks"
# The guard logs the disk it chose, and only once the installer has been told
new_case d84-guard-no-disk-log "$LAB"
sub "        test -n \"\$reason\" || logger -t ozo-guard \"The OS disk is /dev/\$1, at SCSI LUN 0.\" || :; \\\n" ""
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the guard in partman/early_command doesn't log 'The OS disk is /dev/sda, ...' with logger for a first disk of the minimum size"
new_case d85-guard-disk-log-by-name "$LAB"
sub "The OS disk is /dev/\$1," "The OS disk is /dev/sda,"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the guard in partman/early_command doesn't log 'The OS disk is /dev/sdc, ...' with logger for data disks before the first disk"
new_case d86-guard-disk-log-before-debconf "$LAB"
sub "        test -n \"\$reason\" || logger -t ozo-guard \"The OS disk is /dev/\$1, at SCSI LUN 0.\" || :; \\\n" ""
sub "    if test -z \"\$reason\"; then \\\n        for question" "    if test -z \"\$reason\"; then \\\n        logger -t ozo-guard \"The OS disk is /dev/\$1, at SCSI LUN 0.\" || :; \\\n        for question"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the guard in partman/early_command logs 'The OS disk is ...' although debconf-set failed"
# A logger that fails never stops the install; the disk is logged once, with the tag, and only once both debconf-set calls have worked (Contesta's third audit)
new_case d87-guard-disk-log-failure-exits "$LAB"
sub "SCSI LUN 0.\" || :; \\\n" "SCSI LUN 0.\" || exit 1; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the guard in partman/early_command must let a good machine through quietly to /dev/sda when logger fails, but exits 1"
new_case d88-guard-disk-log-in-debconf-loop "$LAB"
sub "        test -n \"\$reason\" || logger -t ozo-guard \"The OS disk is /dev/\$1, at SCSI LUN 0.\" || :; \\\n" ""
sub "which disk to use.\"; \\\n        done" "which disk to use.\"; \\\n            test -n \"\$reason\" || logger -t ozo-guard \"The OS disk is /dev/\$1, at SCSI LUN 0.\" || :; \\\n        done"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the guard in partman/early_command logs 'The OS disk is ...' 2 times for a first disk of the minimum size, expected once" "disk: the guard in partman/early_command must stop, and log no chosen disk, if only the debconf-set of grub-installer/bootdev fails"
new_case d89-guard-disk-log-twice "$LAB"
sub "SCSI LUN 0.\" || :; \\\n" "SCSI LUN 0.\" || :; \\\n        logger -t ozo-guard \"The OS disk is /dev/\$1, at SCSI LUN 0.\" || :; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the guard in partman/early_command logs 'The OS disk is ...' 2 times for a first disk of the minimum size, expected once"
new_case d90-guard-disk-log-other-tag "$LAB"
sub "logger -t ozo-guard \"The OS disk" "logger -t other \"The OS disk"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the guard in partman/early_command logs 'The OS disk is ...' without 'logger -t ozo-guard' for a first disk of the minimum size"
new_case d91-guard-disk-log-no-tag "$LAB"
sub "logger -t ozo-guard \"The OS disk" "logger \"The OS disk"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: disk: the guard in partman/early_command logs 'The OS disk is ...' without 'logger -t ozo-guard' for a first disk of the minimum size"

}
new_case d05-guard-threshold "$LAB"
sub "-ge 75497472" "-ge 7549747"
expect 1 "disk: the guard in partman/early_command doesn't stop for a first disk one sector under the minimum"
new_case d06-guard-no-wait "$LAB"
sub "        while :; do sleep 3600 || tail -f /dev/null; done; \\\n" "        exit 1; \\\n"
expect 1 "disk: the guard in partman/early_command doesn't stop for a missing first disk (exit 1, waited: False)"
new_case d07-guard-missing-disk-passes "$LAB"
sub "|| size=0" "|| size=99999999999"
expect 1 "disk: the guard in partman/early_command doesn't stop for a missing first disk"
new_case d08-guard-stops-good-disk "$LAB"
sub "-ge 75497472" "-ge 85497472"
expect 1 "disk: the guard in partman/early_command stops for a first disk of the minimum size"
new_case d09-debconf-set "$LAB"
sub "    size=\$(cat" "    debconf-set partman-auto/disk /dev/sdb; \\\n    size=\$(cat"
expect 1 "disk: the guard in partman/early_command sets partman-auto/disk to '/dev/sdb' for a missing first disk, which it must refuse"
new_case d10-header-disk-differs "$LAB"
sub "# OS disk     : SCSI LUN 0," "# OS disk     : /dev/sda,"
expect 1 "disk: header 'OS disk' is '/dev/sda, at least 36 GiB"
new_case d11-no-method "$LAB"
sub "d-i partman-auto/method string lvm\n" ""
expect 1 "disk: partman-auto/method is not set, so the checks can't confirm which disk is partitioned"
new_case d12-guard-busy-wait "$LAB"
sub "while :; do sleep 3600 || tail -f /dev/null; done;" "while :; do :; done;"
expect 1 "disk: the guard in partman/early_command didn't finish within 10 s for a missing first disk"
new_case d13-guard-unknown-command "$LAB"
sub "    fi\n\n### Packages" "    fi; \\\n    id -u\n\n### Packages"
expect 1 "disk: the guard in partman/early_command uses a command the test doesn't provide (exit 127) for a first disk of the minimum size"
new_case d14-header-os-disk-malformed "$LAB"
sub "# OS disk     : SCSI LUN 0, at least 36 GiB" "# OS disk     : SCSI LUN 0"
expect 1 "disk: header 'OS disk' is 'SCSI LUN 0"
new_case d15-guard-absolute-path "$LAB"
sub "    size=\$(cat" "    /usr/bin/id -u > /dev/null; \\\n    size=\$(cat"
expect 1 "disk: the guard in partman/early_command runs '/usr/bin/id' by its path"
new_case d16-guard-path-in-substitution "$LAB"
# The $ is preseed text, not a shell expansion
# shellcheck disable=SC2016
sub "    size=\$(cat" '    test "$(/usr/bin/id -u)" = 0 || true; \\n    size=$(cat'
expect 1 "disk: the guard in partman/early_command runs '/usr/bin/id' by its path"
new_case d17-guard-masked-127 "$LAB"
sub "    size=\$(cat" "    nosuchcmd || true; \\\n    size=\$(cat"
expect 1 "disk: the guard in partman/early_command uses a command the test doesn't provide ('nosuchcmd') for a first disk of the minimum size, and hides its exit 127"
new_case d18-debconf-set-selections-early "$LAB"
sub "d-i partman/early_command string \\" "d-i preseed/early_command string echo 'd-i partman-auto/disk string /dev/sdb' | debconf-set-selections\nd-i partman/early_command string \\"
expect 1 "disk: preseed/early_command runs debconf-set or debconf-set-selections and names partman-auto/disk"
new_case d19-debconf-set-late "$LAB"
sub "d-i preseed/late_command string \\\n" "d-i preseed/late_command string \\\n    debconf-set \"grub-installer/bootdev\" /dev/sdb; \\\n"
expect 1 "disk: preseed/late_command runs debconf-set or debconf-set-selections and names partman-auto/disk"
# Hyper-V virtual machines only, with no override; what a refused install shows; and the ISO's SSH public key
# The $ and quotes in these cases are preseed text
# shellcheck disable=SC2016
{
VM_TEST='if test "$vendor" = "Microsoft Corporation" && test "$product" = "Virtual Machine"; then'
new_case d26-guard-any-computer "$LAB"
sub "$VM_TEST" "if true; then"
expect 1 "disk: the guard in partman/early_command doesn't stop for a QEMU computer (exit 0" "doesn't stop for a computer with no SMBIOS strings (exit 0"
new_case d27-guard-result-ignored "$LAB"
sub '    if test -n "$reason"; then' '    reason=; if test -n "$reason"; then'
expect 1 "disk: the guard in partman/early_command doesn't stop for a QEMU computer (exit 0"
new_case d28-guard-vendor-only "$LAB"
sub ' && test "$product" = "Virtual Machine"; then' "; then"
expect 1 "disk: the guard in partman/early_command doesn't stop for a Microsoft computer that isn't a virtual machine (exit 0"
new_case d29-guard-product-only "$LAB"
sub 'if test "$vendor" = "Microsoft Corporation" && test' "if test"
expect 1 "disk: the guard in partman/early_command doesn't stop for another vendor's 'Virtual Machine' (exit 0"
new_case d30-guard-vendor-or-product "$LAB"
sub '"Microsoft Corporation" && test' '"Microsoft Corporation" || test'
expect 1 "doesn't stop for a Microsoft computer that isn't a virtual machine (exit 0" "doesn't stop for another vendor's 'Virtual Machine' (exit 0"
new_case d31-guard-override "$LAB"
sub "$VM_TEST" "if grep -qw 'ozo.guard=any-vm' /proc/cmdline || { ${VM_TEST#if }"
sub '"Virtual Machine"; then' '"Virtual Machine"; }; then'
expect 1 "disk: the guard in partman/early_command doesn't stop for a QEMU computer with ozo.guard=any-vm on the boot line (exit 0"
new_case d32-guard-product-prefix "$LAB"
sub 'test "$product" = "Virtual Machine"; then' 'echo "$product" | grep -q "^Virtual Machine"; then'
expect 1 "disk: the guard in partman/early_command doesn't stop for a product name that only starts with 'Virtual Machine' (exit 0"
new_case d33-guard-no-message "$LAB"
sub '            echo "  Nothing was written to any disk."; \\n' ""
expect 1 "disk: the guard in partman/early_command doesn't show 'Nothing was written' on console 9 for a missing first disk"
new_case d34-guard-hidden-message "$LAB"
sub "            awk 'BEGIN" "            : 'BEGIN"
expect 1 "disk: the guard in partman/early_command doesn't show '\\x1b[12;9]' on console 9 for a QEMU computer"
new_case d35-guard-message-on-stderr "$LAB"
sub "        } > /dev/tty9" "        } >&2"
expect 1 "disk: the guard in partman/early_command doesn't show 'Turn this computer off' on console 9 for a missing first disk"
new_case d36-guard-key-not-required "$LAB"
sub "'ozo.rootkey=1' /proc/cmdline" "'ozo.rootkey=2' /proc/cmdline"
expect 1 "disk: the guard in partman/early_command doesn't stop for ozo.rootkey=1 and no key file (exit 0" "doesn't stop for ozo.rootkey=1 and an empty key file (exit 0"
new_case d37-guard-refuses-good-key "$LAB"
sub "! test -s /ozo-root-keys.cfg" "test -s /ozo-root-keys.cfg"
expect 1 "disk: the guard in partman/early_command stops for ozo.rootkey=1 and a key (exit -9"
new_case d38-guard-flag-prefix "$LAB"
sub "grep -qwF 'ozo.rootkey=1'" "grep -qF 'ozo.rootkey=1'"
expect 1 "disk: the guard in partman/early_command stops for ozo.rootkey=10 and no key file (exit -9"
new_case d39-guard-always-talks "$LAB"
sub '    if test -n "$reason"; then' '    echo hello > /dev/tty9; if test -n "$reason"; then'
expect 1 "disk: the guard in partman/early_command shows a message for a first disk of the minimum size, which it lets through"
new_case d40-guard-disk-no-try-again "$LAB"
sub "off, or try again." "off."
expect 1 "disk: the guard in partman/early_command must say 'or try again' for a wrong disk and nothing else, but gets it wrong for a missing first disk"
new_case d41-guard-hyper-v-try-again "$LAB"
sub 'Hyper-V virtual machine."; \\n    action="Turn this computer off.";' 'Hyper-V virtual machine."; \\n    action="Turn this computer off, or try again.";'
expect 1 "must say 'or try again' for a wrong disk and nothing else, but gets it wrong for a QEMU computer"
# The reason line, per kind of refusal (Contesta's B05), and the SMBIOS strings matched exactly (B04)
new_case d57-guard-no-reason "$LAB"
sub '            echo "  $reason"; \\n' ""
expect 1 "disk: the guard in partman/early_command must show the reason 'The first disk (SCSI LUN 0) is missing or smaller than 36 GiB.' for a missing first disk, but shows no known reason"
new_case d58-guard-computer-reason "$LAB"
sub "This computer isn't a Hyper-V virtual machine." "The first disk (SCSI LUN 0) is missing or smaller than 36 GiB."
expect 1 "virtual machine.\" for a QEMU computer, but shows 'The first disk (SCSI LUN 0) is missing or smaller than 36 GiB.'"
new_case d59-guard-disk-reason "$LAB"
sub 'reason="The first disk (SCSI LUN 0) is missing or smaller than 36 GiB."' 'reason="The first disk (SCSI LUN 0) is missing or smaller than 30 GiB."'
expect 1 "smaller than 36 GiB.' for a 10 GiB first disk, but shows no known reason"
new_case d60-guard-missing-key-reason "$LAB"
sub "This ISO should hold an SSH public key, but it's missing." "The first disk (SCSI LUN 0) is missing or smaller than 36 GiB."
expect 1 "for ozo.rootkey=1 and no key file, but shows 'The first disk (SCSI LUN 0) is missing or smaller than 36 GiB.'"
new_case d61-guard-vendor-prefix "$LAB"
sub 'test "$vendor" = "Microsoft Corporation" &&' 'echo "$vendor" | grep -q "^Microsoft Corporation" &&'
expect 1 "disk: the guard in partman/early_command doesn't stop for a vendor name that only starts with 'Microsoft Corporation' (exit 0"
new_case d62-guard-product-suffix "$LAB"
sub 'test "$product" = "Virtual Machine"; then' 'echo "$product" | grep -q "Virtual Machine$"; then'
expect 1 "disk: the guard in partman/early_command doesn't stop for a product name that only ends with 'Virtual Machine' (exit 0"
# The late_command block that adds the ISO's SSH public key for root
new_case key01-no-key-block "$LAB"
sub "    if test -s /ozo-root-keys.cfg; then" "    if test -s /ozo-other.cfg; then"
expect 1 "key: preseed/late_command has no 'if test -s /ozo-root-keys.cfg; then ...; fi'"
new_case key02-key-errors-ignored "$LAB"
sub "    if test -s /ozo-root-keys.cfg; then" "    set +e; \\\n    if test -s /ozo-root-keys.cfg; then"
expect 1 "key: the key block in preseed/late_command must be a top-level command after 'set -e'"
new_case key03-key-hidden-failure "$LAB"
sub "ozo-root-key.log; \\\n    fi" "ozo-root-key.log; \\\n    fi || true"
expect 1 "key: preseed/late_command has no 'if test -s /ozo-root-keys.cfg; then ...; fi'"
new_case key04-key-overwrites "$LAB"
sub "cat /ozo-root-keys.cfg >> " "cat /ozo-root-keys.cfg > "
expect 1 "key: with a key, and one already there, root's authorized_keys is"
new_case key05-key-file-mode "$LAB"
sub "chmod 0600 /target/root" "chmod 0644 /target/root"
expect 1 "key: with two keys, authorized_keys is 644 and its folder 700, expected 600 and 700"
new_case key06-key-folder-mode "$LAB"
sub "        chmod 0700 /target/root/.ssh; \\\n" ""
expect 1 "and its folder 755, expected 600 and 700"
new_case key07-damaged-key-added "$LAB"
sub "        chroot /target ssh-keygen -lf - < /ozo-root-keys.cfg > /target/root/ozo-root-key.log; \\\n" "        cat /ozo-root-keys.cfg > /target/root/ozo-root-key.log; \\\n"
expect 1 "key: with a damaged key, the key block in preseed/late_command exits 0"
new_case key08-one-good-key-enough "$LAB"
sub '        test "$good" -eq "$(grep -c '"''"' /ozo-root-keys.cfg)"; \\n' ""
expect 1 "key: with a good key and a damaged one, the key block in preseed/late_command exits 0"
new_case key09-key-required "$LAB"
sub "        echo 'ozo-root-key: none;" "        false; echo 'ozo-root-key: none;"
expect 1 "key: with no key, the key block in preseed/late_command exits 1"
new_case key10-key-in-the-file "$LAB"
sub "### Packages" "# ssh-ed25519 AAAA\n### Packages"
expect 1 "key: the file holds an SSH public key"
new_case key11-key-before-expiry "$LAB"
sub "    in-target chage -d 0 root; \\\n" ""
sub "ozo-root-key.log; \\\n    fi" "ozo-root-key.log; \\\n    fi; \\\n    in-target chage -d 0 root"
expect 1 "key: the key block in preseed/late_command must come after 'in-target chage -d 0 root'"
new_case key12-wc-misses-newline "$LAB"
sub "good=\$(grep -c '' /target/root/ozo-root-key.log) || good=0" 'good=$(wc -l < /target/root/ozo-root-key.log)'
sub "\$(grep -c '' /ozo-root-keys.cfg)" '$(wc -l < /ozo-root-keys.cfg)'
expect 1 "key: with a good key and a damaged one with no newline, the key block in preseed/late_command exits 0" "key: with a good key with no newline, the key block in preseed/late_command exits 1"
# The installer has no ssh-keygen of its own (Contesta's B15, B15b); and the log (B14)
new_case key13-ssh-keygen-in-installer "$LAB"
sub "chroot /target ssh-keygen" "ssh-keygen"
expect 1 "key: with two keys, the key block in preseed/late_command exits 127"
new_case key14-ssh-keygen-other-chroot "$LAB"
sub "chroot /target ssh-keygen" "chroot /mnt ssh-keygen"
expect 1 "key: with two keys, the key block in preseed/late_command exits 125"
new_case key15-log-not-kept "$LAB"
sub "log in with the key\" >> /target/root/ozo-root-key.log; \\\n" "log in with the key\" >> /target/root/ozo-root-key.log; \\\n        : > /target/root/ozo-root-key.log; \\\n"
expect 1 "key: with two keys, /target/root/ozo-root-key.log holds '', expected each key's fingerprint"
new_case key16-log-elsewhere "$LAB"
sub "this ISO has no SSH public key' > /target/root/ozo-root-key.log" "this ISO has no SSH public key' > /target/root/ozo.log"
expect 1 "key: with no key, /target/root/ozo-root-key.log holds None, expected each key's fingerprint, or 'none' for no key"
# With the key, root's password locked and not expired; without it, or after a failure, still expired
new_case key17-unexpire-without-lock "$LAB"
sub "        chroot /target usermod -p '!' root; \\\n" ""
expect 1 "key: with two keys, root's password is not locked and not expired, expected locked and not expired"
new_case key18-lock-without-unexpire "$LAB"
sub "        chroot /target chage -d -1 root; \\\n" ""
expect 1 "key: with two keys, root's password is locked and expired, expected locked and not expired"
new_case key19-unexpire-before-lock "$LAB"
sub "        chroot /target usermod -p '!' root; \\\n        chroot /target chage -d -1 root; \\\n" "        chroot /target chage -d -1 root; \\\n        chroot /target usermod -p '!' root; \\\n"
expect 1 "key: with a lock that fails, root's password is not locked and not expired, expected not locked and expired"
new_case key20-lock-before-key-written "$LAB"
sub "        mkdir -p /target/root/.ssh; \\\n" "        chroot /target usermod -p '!' root; \\\n        mkdir -p /target/root/.ssh; \\\n"
expect 1 "key: with an authorized_keys that can't be written, root's password is locked and expired, expected not locked and expired"
new_case key21-lock-without-key "$LAB"
sub "        echo 'ozo-root-key: none" "        chroot /target usermod -p '!' root; \\\n        chroot /target chage -d -1 root; \\\n        echo 'ozo-root-key: none"
expect 1 "key: with no key, root's password is locked and not expired, expected not locked and expired"
new_case key22-other-ageing-in-key-block "$LAB"
sub "        chroot /target usermod -p '!' root; \\\n" "        chroot /target usermod -p '!' root; \\\n        chroot /target chage -M 5 root; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: policy: 'chroot /target chage -M 5 root' runs after 'in-target chage -d 0 root'"
new_case key23-lock-outside-key-block "$LAB"
sub "    in-target dkms status; \\\n" "    in-target dkms status; \\\n    chroot /target usermod -L root; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: policy: 'chroot /target usermod -L root' runs after 'in-target chage -d 0 root'"
# The lock removes the hash (usermod -L keeps it, for an unlock to bring back), the un-expiry empties
# the last change (a date depends on the installer's clock, here 1970-01-01), and a key joins no line
new_case key24-lock-keeps-hash "$LAB"
sub "        chroot /target usermod -p '!' root; \\\n" "        chroot /target usermod -L root; \\\n"
expect 1 "key: with two keys, root's password is not locked and not expired, expected locked and not expired" "policy: 'chroot /target usermod -L root' runs after 'in-target chage -d 0 root'"
new_case key25-unexpire-by-date "$LAB"
sub "        chroot /target chage -d -1 root; \\\n" "        chroot /target chage -d \"\$(date +%F)\" root; \\\n"
expect 1 "key: with two keys, root's password is locked and expired, expected locked and not expired" "runs after 'in-target chage -d 0 root'"
new_case key26-key-joins-last-line "$LAB"
sub "        test ! -s /target/root/.ssh/authorized_keys || test -z \"\$(tail -c 1 /target/root/.ssh/authorized_keys)\" || echo >> /target/root/.ssh/authorized_keys; \\\n" ""
expect 1 "key: with a key, and one already there with no newline, root's authorized_keys is"
# The check that authorized_keys ends with the ISO's keys, and the lock and un-expiry only after it, once each,
# as plain statements of the key block's then-part (Contesta's audit of D25)
new_case key27-key-check-replaced "$LAB"
sub '        test "$(tail -c "$(wc -c < /ozo-root-keys.cfg)" /target/root/.ssh/authorized_keys)" = "$(cat /ozo-root-keys.cfg)"; \\n' '        :; \\n'
expect 1 "key: with two keys appended as only the first, root's password is locked and not expired, expected not locked and expired" "policy: 'chroot /target chage -d -1 root' runs after 'in-target chage -d 0 root'"
new_case key28-lock-before-key-check "$LAB"
sub "        chroot /target usermod -p '!' root; \\\n        chroot /target chage -d -1 root; \\\n" ""
sub "        chmod 0600 /target/root/.ssh/authorized_keys; \\\n" "        chmod 0600 /target/root/.ssh/authorized_keys; \\\n        chroot /target usermod -p '!' root; \\\n        chroot /target chage -d -1 root; \\\n"
expect 1 "key: with two keys appended as only the first, root's password is locked and not expired, expected not locked and expired" "policy: 'chroot /target chage -d -1 root' runs after 'in-target chage -d 0 root'"
new_case key29-unexpire-in-else "$LAB"
sub "        echo 'ozo-root-key: none" "        grep -qw ozo.unexpire /proc/cmdline && chroot /target chage -d -1 root; \\\n        echo 'ozo-root-key: none"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: policy: 'chroot /target chage -d -1 root' runs after 'in-target chage -d 0 root'"
new_case key30-unexpire-behind-or "$LAB"
sub "        chroot /target chage -d -1 root; \\\n" "        grep -qw ozo.unexpire /proc/cmdline || chroot /target chage -d -1 root; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: policy: 'chroot /target chage -d -1 root' runs after 'in-target chage -d 0 root'"
new_case key31-unexpire-in-nested-if "$LAB"
sub "        chroot /target chage -d -1 root; \\\n" "        if grep -qw ozo.unexpire /proc/cmdline; then chroot /target chage -d -1 root; fi; \\\n"
expect 1 "FAIL ozo-linux-lab-debian-13-vm.cfg: policy: 'chroot /target chage -d -1 root' runs after 'in-target chage -d 0 root'"
new_case d42-guard-wait-ends-with-sleep "$LAB"
sub "while :; do sleep 3600 || tail -f /dev/null; done; \\\n" "while sleep 3600; do :; done; \\\n        exit 1; \\\n"
expect 1 "disk: the guard in partman/early_command doesn't keep waiting, quietly, when sleep and debconf-set fail (exit 1)"
new_case d43-guard-spins "$LAB"
sub " || tail -f /dev/null; done" "; done"
expect 1 "doesn't keep waiting, quietly, when sleep and debconf-set fail (exit -9)"
new_case d44-guard-wait-ends-with-tail "$LAB"
sub "while :; do sleep 3600 || tail -f /dev/null; done" "sleep 3600 || tail -f /dev/null"
expect 1 "doesn't keep waiting, quietly, when sleep and debconf-set fail (exit"
new_case d45-guard-failed-undo-ends-wait "$LAB"
sub "debconf-set partman-auto/method '' || :; " "debconf-set partman-auto/method '' || exit 1; "
expect 1 "doesn't keep waiting, quietly, when sleep and debconf-set fail (exit 1)"
new_case d46-guard-method-kept "$LAB"
sub "debconf-set partman-auto/method '' || :; " ":; "
expect 1 "disk: the guard in partman/early_command doesn't take back partman-auto/method with debconf-set before it waits for a QEMU computer"
new_case d47-guard-confirm-kept "$LAB"
sub "for question in partman/confirm partman/confirm_nooverwrite" "for question in partman/confirm"
expect 1 "doesn't take back partman/confirm_nooverwrite with debconf-set before it waits for a missing first disk"
new_case d48-guard-answers-still-true "$LAB"
sub 'debconf-set "$question" false' 'debconf-set "$question" true'
expect 1 "doesn't take back partman/confirm, partman/confirm_nooverwrite, partman-lvm/confirm, partman-lvm/confirm_nooverwrite, partman-lvm/device_remove_lvm, partman-md/device_remove_md with"
new_case d49-guard-undo-after-wait "$LAB"
sub "        debconf-set partman-auto/method '' || :; \\\n" ""
sub "while :; do sleep 3600 || tail -f /dev/null; done; \\\n" "while :; do sleep 3600 || tail -f /dev/null; done; \\\n        debconf-set partman-auto/method '' || :; \\\n"
expect 1 "doesn't take back partman-auto/method with debconf-set before it waits"
new_case d50-guard-always-undoes "$LAB"
sub '    if test -n "$reason"; then' '    debconf-set partman/confirm false; if test -n "$reason"; then'
expect 1 "disk: the guard in partman/early_command changes partman/confirm for a first disk of the minimum size, which it lets through"
new_case d51-guard-wait-ends-after-good-sleep "$LAB"
sub "while :; do sleep 3600 || tail -f /dev/null; done" "until sleep 3600; do tail -f /dev/null; done"
expect 1 "disk: the guard in partman/early_command doesn't stop for a missing first disk (exit 0, waited: False)"
new_case d52-guard-wait-ends-after-9-rounds "$LAB"
sub "        while :; do sleep 3600 ||" '        round=0; \\n        while test "$round" -lt 9; do round=$((round + 1)); sleep 3600 ||'
expect 1 "disk: the guard in partman/early_command doesn't stop for a missing first disk (exit 0, waited: False)"
new_case d53-unknown-partman-answer "$LAB"
sub "d-i partman/confirm boolean true\n" "d-i partman/confirm boolean true\nd-i partman-auto/init_automatically_partition select regular\n"
expect 1 "disk: partman-auto/init_automatically_partition may let partitioning run unasked"
new_case d54-unknown-partman-module "$LAB"
sub "d-i partman/confirm boolean true\n" "d-i partman/confirm boolean true\npartman-crypto partman-crypto/confirm boolean true\n"
expect 1 "disk: partman-crypto/confirm may let partitioning run unasked"
new_case d55-early-command-replaces-guard "$LAB"
sub "d-i partman/early_command string \\" "d-i preseed/early_command string debconf-set partman/early_command true\nd-i partman/early_command string \\"
expect 1 "disk: a lab file must have no preseed/early_command"
new_case d56-early-command-selections "$LAB"
sub "d-i partman/early_command string \\" "d-i preseed/early_command string echo 'd-i partman/early_command string true' | debconf-set-selections\nd-i partman/early_command string \\"
expect 1 "disk: a lab file must have no preseed/early_command"
new_case w44-root-expired-late "$LAB"
sub "    in-target chage -d 0 root; \\\n" ""
sub "    in-target dkms status; \\\n" "    in-target dkms status; \\\n    in-target chage -d 0 root; \\\n"
expect 1 "policy: 'in-target chage -d 0 root' must come straight after 'set -e' in preseed/late_command"
}
# guided_size: a number must be at least the logical volumes' total, and readable
new_case l01-guided-size-too-small "$LAB"
sub "guided_size string 36 GB" "guided_size string 30 GB"
expect 1 "lvm: partman-auto-lvm/guided_size is 30 GB but the recipe's logical volumes need 35000 MB"
new_case l02-volume-grows-past-size "$LAB"
sub "4000 4000 4000 linux-swap" "5001 5001 5001 linux-swap"
expect 1 "lvm: partman-auto-lvm/guided_size is 36 GB but the recipe's logical volumes need 36001 MB"
new_case l03-guided-size-unreadable "$LAB"
sub "guided_size string 36 GB" "guided_size string 40 GiB"
expect 1 "lvm: partman-auto-lvm/guided_size is '40 GiB', which the checks can't read"
new_case l04-guided-size-kilobytes "$LAB"
sub "guided_size string 36 GB" "guided_size string 34999999 kB"
expect 1 "lvm: partman-auto-lvm/guided_size is 34999999 kB but the recipe's logical volumes need 35000 MB"
# A size that fills the volume group gives the last volume all the free space (the swap bug found on 2026-12-09)
FILLS="so the last logical volume takes all the free space, whatever its maximum"
new_case l05-guided-size-max "$LAB"
sub "guided_size string 36 GB" "guided_size string max"
expect 1 "lvm: partman-auto-lvm/guided_size is 'max', $FILLS"
new_case l06-guided-size-missing "$LAB"
sub "d-i partman-auto-lvm/guided_size string 36 GB\n" ""
expect 1 "lvm: partman-auto-lvm/guided_size is '', $FILLS"
new_case l07-guided-size-100-percent "$LAB"
sub "guided_size string 36 GB" "guided_size string 100%"
expect 1 "lvm: partman-auto-lvm/guided_size is '100%', $FILLS"
new_case p15-guided-size-fits "$LAB"
sub "guided_size string 36 GB" "guided_size string 37 GB"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
new_case p16-guided-size-equal "$LAB"
sub "guided_size string 36 GB" "guided_size string 35 GB"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
new_case p17-guided-size-terabytes "$LAB"
sub "guided_size string 36 GB" "guided_size string 0.035 TB"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
new_case p18-guided-size-without-lvm "$LAB"
sub "partman-auto/method string lvm" "partman-auto/method string regular"
sub "guided_size string 36 GB" "guided_size string 1 GB"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
new_case p19-guided-size-max-unbounded "$LAB"
sub "guided_size string 36 GB" "guided_size string max"
sub "4000 4000 4000 linux-swap" "4000 4000 -1 linux-swap"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
new_case p20-guided-size-percent "$LAB"
sub "guided_size string 36 GB" "guided_size string 99%"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
# The layout must fit the header's minimum disk: 36 GiB is 38,655 MB, which leaves the volume group about 37,014 MB (p15 is just under)
new_case l08-guided-size-too-large "$LAB"
sub "guided_size string 36 GB" "guided_size string 900 GB"
expect 1 "lvm: partman-auto-lvm/guided_size is 900 GB but the volume group may have only 37014 MB on the header's 36 GiB disk"
new_case l09-guided-size-just-too-large "$LAB"
sub "guided_size string 36 GB" "guided_size string 37.1 GB"
expect 1 "lvm: partman-auto-lvm/guided_size is 37.1 GB but the volume group may have only 37014 MB on the header's 36 GiB disk"
new_case l10-volumes-too-large "$LAB"
sub "10000 10000 10000 ext4 \\\n            \$lvmok{ } lv_name{ root }" "13000 13000 13000 ext4 \\\n            \$lvmok{ } lv_name{ root }"
expect 1 "disk: the recipe's minimum sizes total 39624 MB but the header's 36 GiB disk has room for 38638 MB"
new_case l11-boot-too-large "$LAB"
sub "1024 1024 1024 ext4" "3500 3500 3500 ext4"
expect 1 "disk: the recipe's minimum sizes total 39100 MB but the header's 36 GiB disk has room for 38638 MB"
new_case l12-layout-too-large-without-lvm "$LAB"
sub "partman-auto/method string lvm" "partman-auto/method string regular"
sub "10000 10000 10000 ext4 \\\n            \$lvmok{ } lv_name{ root }" "13000 13000 13000 ext4 \\\n            \$lvmok{ } lv_name{ root }"
expect 1 "disk: the recipe's minimum sizes total 39624 MB but the header's 36 GiB disk has room for 38638 MB"
new_case l13-boot-grows "$LAB"
sub "1024 1024 1024 ext4" "1024 2000 -1 ext4"
expect 1 "lvm: partman-auto-lvm/guided_size is 36 GB but the volume group may have only 35000 MB on the header's 36 GiB disk"
new_case l14-guided-size-small-percent "$LAB"
sub "guided_size string 36 GB" "guided_size string 90%"
expect 1 "lvm: partman-auto-lvm/guided_size is 90%, which is 33313 MB on the header's 36 GiB disk, but the recipe's logical volumes need 35000 MB"
new_case l15-swap-sized-by-ram "$LAB"
sub "4000 4000 4000 linux-swap" "100% 100% 100% linux-swap"
expect 1 "has a size the checks can't read; use a number of MB"
new_case l16-header-minimum-too-small "$LAB"
sub_all "36 GiB" "34 GiB"
sub_all "75497472" "71303168"
expect 1 "disk: the recipe's minimum sizes total 36624 MB but the header's 34 GiB disk has room for 36491 MB"
new_case l17-boot-grows-to-a-maximum "$LAB"
sub "1024 1024 1024 ext4" "1024 2000 2500 ext4"
expect 1 "lvm: partman-auto-lvm/guided_size is 36 GB but the volume group may have only 35538 MB on the header's 36 GiB disk"
new_case p21-priority-and-maximum-too-large "$LAB"
sub "10000 10000 10000 ext4 \\\n            \$lvmok{ } lv_name{ root }" "10000 90000 90000 ext4 \\\n            \$lvmok{ } lv_name{ root }"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."

# SSH
new_case ssh01-password-yes "$LAB"
sub "echo 'PasswordAuthentication no'" "echo 'PasswordAuthentication yes'"
expect 1 "ssh: the drop-in sets PasswordAuthentication to 'yes', expected no"
new_case ssh02-no-kbd "$LAB"
sub "        echo 'KbdInteractiveAuthentication no'; \\\n" ""
expect 1 "ssh: the drop-in sets KbdInteractiveAuthentication to None, expected no"
new_case ssh03-root-yes "$LAB"
sub "echo 'PermitRootLogin prohibit-password'" "echo 'PermitRootLogin yes'"
expect 1 "ssh: the drop-in sets PermitRootLogin to 'yes', expected prohibit-password or without-password or no"
new_case ssh04-first-wins "$LAB"
sub "echo 'PermitRootLogin prohibit-password'" "echo 'PasswordAuthentication yes'; \\\n        echo 'PermitRootLogin prohibit-password'"
expect 1 "ssh: the drop-in sets PasswordAuthentication to 'yes', expected no"
new_case ssh05-debconf-password "$LAB"
sub "openssh-server/password-authentication boolean false" "openssh-server/password-authentication boolean true"
expect 1 "ssh: openssh-server/password-authentication is 'true', expected 'false'"
new_case ssh06-no-dropin "$LAB"
sub "} > /target/etc/ssh/sshd_config.d/10-ozo-linux-lab.conf" "} > /target/etc/ssh/sshd_config"
expect 1 "ssh: preseed/late_command writes no /target/etc/ssh/sshd_config.d/*.conf drop-in with echo"
new_case ssh07-debconf-root "$LAB"
sub "openssh-server/permit-root-login boolean true" "openssh-server/permit-root-login boolean false"
expect 1 "ssh: openssh-server/permit-root-login is 'false', expected 'true'"
new_case ssh08-challenge-response "$LAB"
sub "        echo 'PermitRootLogin prohibit-password'; \\\n" "        echo 'ChallengeResponseAuthentication yes'; \\\n        echo 'PermitRootLogin prohibit-password'; \\\n"
expect 1 "ssh: the drop-in sets KbdInteractiveAuthentication to 'yes', expected no"
new_case ssh09-match-block "$LAB"
sub "        echo 'KbdInteractiveAuthentication no'; \\\n" "        echo 'KbdInteractiveAuthentication no'; \\\n        echo 'Match User root'; \\\n        echo 'PasswordAuthentication yes'; \\\n"
expect 1 "ssh: 10-ozo-linux-lab.conf has 'Match User root'; the checks don't evaluate Match or Include"
new_case ssh10-sed-after "$LAB"
sub "    sed -i 's/^ -nobackups" "    sed -i 's/PasswordAuthentication no/PasswordAuthentication yes/' /target/etc/ssh/sshd_config.d/10-ozo-linux-lab.conf; \\\n    sed -i 's/^ -nobackups"
expect 1 "config: preseed/late_command runs 'sed -i"
new_case ssh11-printf-drop-in "$LAB"
sub "    sed -i 's/^ -nobackups" "    printf 'PasswordAuthentication yes' > /target/etc/ssh/sshd_config.d/00-x.conf; \\\n    sed -i 's/^ -nobackups"
expect 1 "config: preseed/late_command writes /target/etc/ssh/sshd_config.d/00-x.conf with '>' in a form the checks don't read"
new_case ssh12-echo-main-config "$LAB"
sub "} > /target/etc/ssh/sshd_config.d/10-ozo-linux-lab.conf" "} > /target/etc/ssh/sshd_config"
expect 1 "config: preseed/late_command writes /target/etc/ssh/sshd_config with '>'"
new_case ssh13-no-task-password-on "$LAB"
sub "tasksel/first multiselect ssh-server" "tasksel/first multiselect standard"
sub "openssh-server/password-authentication boolean false" "openssh-server/password-authentication boolean true"
expect 1 "ssh: openssh-server/password-authentication is 'true', expected 'false'"
new_case ssh14-equals-form "$LAB"
sub "echo 'PermitRootLogin prohibit-password'" "echo 'PasswordAuthentication=yes'; \\\n        echo 'PermitRootLogin prohibit-password'"
expect 1 "ssh: the drop-in sets PasswordAuthentication to 'yes', expected no"
new_case ssh15-world-writable "$LAB"
sub "chmod 0600 /target/etc/ssh" "chmod 0666 /target/etc/ssh"
expect 1 "config: preseed/late_command runs 'chmod 0666"
new_case ssh16-include "$LAB"
sub "        echo 'KbdInteractiveAuthentication no'; \\\n" "        echo 'KbdInteractiveAuthentication no'; \\\n        echo 'Include /etc/ssh/extra.conf'; \\\n"
expect 1 "ssh: 10-ozo-linux-lab.conf has 'Include /etc/ssh/extra.conf'; the checks don't evaluate Match or Include"
new_case ssh17-double-slash-drop-in "$LAB"
sub "    sed -i 's/^ -nobackups" "    echo 'PasswordAuthentication yes' > /target/etc//ssh/sshd_config.d/00-x.conf; \\\n    sed -i 's/^ -nobackups"
expect 1 "ssh: the drop-in sets PasswordAuthentication to 'yes', expected no"
new_case ssh18-double-slash-sed "$LAB"
sub "    sed -i 's/^ -nobackups" "    sed -i 's/no/yes/' /target/etc//ssh/sshd_config.d/10-ozo-linux-lab.conf; \\\n    sed -i 's/^ -nobackups"
expect 1 "on /target/etc//ssh/sshd_config.d/10-ozo-linux-lab.conf; only the echo writes the checks read"
new_case ssh19-empty-passwords "$LAB"
sub "        echo 'KbdInteractiveAuthentication no'; \\\n" "        echo 'KbdInteractiveAuthentication no'; \\\n        echo 'PermitEmptyPasswords yes'; \\\n"
expect 1 "ssh: the drop-in sets PermitEmptyPasswords to 'yes', expected no"

# Automatic updates
new_case u01-reboot-true "$LAB"
sub "Unattended-Upgrade::Automatic-Reboot \"false\";" "Unattended-Upgrade::Automatic-Reboot \"true\";"
expect 1 "updates: preseed/late_command (line" "updates: Unattended-Upgrade::Automatic-Reboot is 'true', expected \"false\""
new_case u02-reboot-unset "$LAB"
sub "        echo 'Unattended-Upgrade::Automatic-Reboot \"false\";'; \\\n" ""
expect 1 "updates: Unattended-Upgrade::Automatic-Reboot is None, expected \"false\""
new_case u03-no-updates-suite "$LAB"
sub "        echo '    \"origin=Debian,codename=trixie-updates\";'; \\\n" ""
expect 1 "updates: no Unattended-Upgrade::Origins-Pattern covers origin=Debian,codename=trixie-updates"
new_case u04-wrong-codename "$LAB"
sub "codename=trixie-security,label" "codename=bookworm-security,label"
expect 1 "updates: no Unattended-Upgrade::Origins-Pattern covers origin=Debian,codename=trixie-security"
new_case u05-periodic-off "$LAB"
sub "APT::Periodic::Unattended-Upgrade \"1\";" "APT::Periodic::Unattended-Upgrade \"0\";"
expect 1 "updates: APT::Periodic::Unattended-Upgrade is '0' in the late_command APT files"
new_case u06-not-installed "$LAB"
sub "pkgsel/update-policy select unattended-upgrades" "pkgsel/update-policy select none"
expect 1 "updates: pkgsel/update-policy is 'none' and pkgsel/include lacks unattended-upgrades"
new_case u07-read-too-early "$LAB"
sub "/target/etc/apt/apt.conf.d/52ozo-linux-lab-unattended-upgrades" "/target/etc/apt/apt.conf.d/10ozo-linux-lab-unattended-upgrades"
expect 1 "updates: Unattended-Upgrade::Automatic-Reboot is set in 10ozo-linux-lab-unattended-upgrades, which APT reads before 50unattended-upgrades"
new_case u08-debconf-off "$LAB"
sub "unattended-upgrades/enable_auto_updates boolean true" "unattended-upgrades/enable_auto_updates boolean false"
expect 1 "updates: unattended-upgrades/enable_auto_updates is false"
new_case u09-no-apt-file "$LAB"
sub "} > /target/etc/apt/apt.conf.d/52ozo-linux-lab-unattended-upgrades" "} > /target/root/52ozo-linux-lab-unattended-upgrades"
expect 1 "updates: preseed/late_command writes no /target/etc/apt/apt.conf.d/ file with echo"
new_case u10-lower-case-reboot-on "$LAB"
sub "        echo 'Unattended-Upgrade::Automatic-Reboot \"false\";'; \\\n" "        echo 'Unattended-Upgrade::Automatic-Reboot \"false\";'; \\\n        echo 'unattended-upgrade::automatic-reboot \"on\";'; \\\n"
expect 1 "updates: preseed/late_command (line" "updates: Unattended-Upgrade::Automatic-Reboot is 'on', expected \"false\""
new_case u11-lower-case-periodic-off "$LAB"
sub "        echo 'Unattended-Upgrade::Automatic-Reboot \"false\";'; \\\n" "        echo 'Unattended-Upgrade::Automatic-Reboot \"false\";'; \\\n        echo 'apt::periodic::unattended-upgrade \"0\";'; \\\n"
expect 1 "updates: APT::Periodic::Unattended-Upgrade is '0' in the late_command APT files"
new_case u12-update-lists-off "$LAB"
sub "Update-Package-Lists \"1\"" "Update-Package-Lists \"0\""
expect 1 "updates: APT::Periodic::Update-Package-Lists is '0' in the late_command APT files"
new_case u13-printf-apt-file "$LAB"
sub "    sed -i 's/^ -nobackups" "    printf 'APT::Periodic::Unattended-Upgrade \"0\";' > /target/etc/apt/apt.conf.d/99x; \\\n    sed -i 's/^ -nobackups"
expect 1 "config: preseed/late_command writes /target/etc/apt/apt.conf.d/99x with '>' in a form the checks don't read"
new_case u14-remove-apt-file "$LAB"
sub "    sed -i 's/^ -nobackups" "    rm /target/etc/apt/apt.conf.d/52ozo-linux-lab-unattended-upgrades; \\\n    sed -i 's/^ -nobackups"
expect 1 "config: preseed/late_command runs 'rm /target/etc/apt/apt.conf.d/"
new_case u15-blacklist "$LAB"
sub "        echo 'Unattended-Upgrade::Automatic-Reboot \"false\";'; \\\n" "        echo 'Unattended-Upgrade::Automatic-Reboot \"false\";'; \\\n        echo 'Unattended-Upgrade::Package-Blacklist { \".\"; };'; \\\n"
expect 1 "updates: 52ozo-linux-lab-unattended-upgrades has 'Unattended-Upgrade::Package-Blacklist"
new_case u16-unknown-key "$LAB"
sub "        echo 'Unattended-Upgrade::Automatic-Reboot \"false\";'; \\\n" "        echo 'Unattended-Upgrade::Automatic-Reboot \"false\";'; \\\n        echo 'APT::Periodic::Enable \"0\";'; \\\n"
expect 1 "updates: 52ozo-linux-lab-unattended-upgrades sets APT::Periodic::Enable, which the checks don't know"
new_case u17-pattern-wrong-label "$LAB"
sub "codename=trixie-updates\";" "codename=trixie-updates,label=Nope\";"
expect 1 "updates: no Unattended-Upgrade::Origins-Pattern covers origin=Debian,codename=trixie-updates"
new_case u18-pattern-extra-field "$LAB"
sub "codename=trixie-updates\";" "codename=trixie-updates,archive=stable\";"
expect 1 "updates: no Unattended-Upgrade::Origins-Pattern covers origin=Debian,codename=trixie-updates"
new_case u19-main-apt-conf "$LAB"
sub "    sed -i 's/^ -nobackups" "    echo 'APT::Periodic::Unattended-Upgrade \"0\";' > /target/etc/apt/apt.conf; \\\n    sed -i 's/^ -nobackups"
expect 1 "config: preseed/late_command writes /target/etc/apt/apt.conf with '>' in a form the checks don't read"
new_case u20-disable-timer "$LAB"
sub "    sed -i 's/^ -nobackups" "    in-target systemctl disable apt-daily-upgrade.timer; \\\n    sed -i 's/^ -nobackups"
expect 1 "updates: preseed/late_command runs 'in-target systemctl disable apt-daily-upgrade.timer', which names 'apt-daily-upgrade.timer'"
new_case u21-mask-service "$LAB"
sub "    sed -i 's/^ -nobackups" "    in-target systemctl mask unattended-upgrades.service; \\\n    sed -i 's/^ -nobackups"
expect 1 "updates: preseed/late_command runs 'in-target systemctl mask unattended-upgrades.service'"
new_case u22-purge-package "$LAB"
sub "    sed -i 's/^ -nobackups" "    in-target apt-get -y purge unattended-upgrades; \\\n    sed -i 's/^ -nobackups"
expect 1 "updates: preseed/late_command runs 'in-target apt-get -y purge unattended-upgrades'"
new_case p04-updates-in-include "$LAB"
sub "pkgsel/update-policy select unattended-upgrades" "pkgsel/update-policy select none"
sub "bash-completion" "bash-completion unattended-upgrades"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."

# Firewall commands
new_case fw01-firewall-cmd "$LAB"
sub "in-target firewall-offline-cmd --remove-service=dhcpv6-client" "in-target firewall-cmd --remove-service=dhcpv6-client"
expect 1 "firewall: 'firewall-cmd' in preseed/late_command"
new_case fw02-permanent "$LAB"
sub "firewall-offline-cmd --remove-service" "firewall-offline-cmd --permanent --remove-service"
expect 1 "firewall: 'firewall-offline-cmd --permanent' in preseed/late_command (no such option)"
new_case fw03-not-in-target "$LAB"
sub "in-target firewall-offline-cmd" "firewall-offline-cmd"
expect 1 "firewall: 'firewall-offline-cmd' in preseed/late_command runs in the installer"
new_case fw04-firewall-cmd-early "$LAB"
sub "d-i partman/early_command string \\" "d-i preseed/early_command string firewall-cmd --reload\nd-i partman/early_command string \\"
expect 1 "firewall: 'firewall-cmd' in preseed/early_command"

# Copies that must still pass
# Not a lab file, whose key block needs the set -e
new_case p01-chage-last-no-set-e "$LAB" other.cfg
sub "# Preseed for the OZO Linux Lab Debian VM" "# Preseed for a Debian VM"
sub "    set -e; \\\n" ""
sub "    in-target chage -d 0 root; \\\n" ""
sub "ozo-root-key.log; \\\n    fi" "ozo-root-key.log; \\\n    fi; \\\n    in-target chage -d 0 root"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
new_case p02-set-e-then-command "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; in-target true"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
new_case p03-chroot-target "$LAB"
sub "in-target chage -d 0 root" "chroot /target chage -d 0 root"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
new_case p05-set-o-errexit "$LAB"
sub "set -e;" "set -o errexit;"
sub "in-target chage -d 0 root" "in-target chage -d 0 root; in-target true"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
new_case p07-without-password-alias "$LAB"
sub "echo 'PermitRootLogin prohibit-password'" "echo 'PermitRootLogin without-password'"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
new_case p08-guard-sandboxed "$LAB"
# The guard stops itself early, letting a missing disk through, if it can write /etc (it runs as root) or find python3 (its PATH isn't minimal); the $ is preseed text
# shellcheck disable=SC2016
sub "    size=\$(cat" "    if test -w /etc || command -v python3 >/dev/null; then exit 0; fi; \\\n    size=\$(cat"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."

new_case p09-chage-d0 "$LAB"
sub "in-target chage -d 0 root" "in-target chage -d0 root"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
new_case p10-chage-lastday "$LAB"
sub "in-target chage -d 0 root" "in-target chage --lastday 0 root"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
new_case p11-not-a-lab-file "$LAB" other.cfg
sub "# Preseed for the OZO Linux Lab Debian VM" "# Preseed for a Debian VM"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."

# Host name: pinned, and forced with netcfg/hostname
new_case r09-hostname-everywhere "$LAB"
sub_all "ozo-lab-debian13" "ozo-lab-other"
expect 1 "requirements: netcfg/hostname is 'ozo-lab-other', expected 'ozo-lab-debian13'" "requirements: netcfg/get_hostname is 'ozo-lab-other', expected 'ozo-lab-debian13'"
new_case r11-hostname-not-forced "$LAB"
sub "d-i netcfg/hostname string ozo-lab-debian13\n" ""
expect 1 "requirements: netcfg/hostname is None, expected 'ozo-lab-debian13'"
new_case r12-get-hostname-differs "$LAB"
sub "d-i netcfg/get_hostname string ozo-lab-debian13" "d-i netcfg/get_hostname string debian"
expect 1 "network: netcfg/get_hostname is 'debian' but netcfg/hostname forces 'ozo-lab-debian13'"
new_case r13-header-hostname-differs "$LAB"
sub "# Hostname    : ozo-lab-debian13" "# Hostname    : debian"
expect 1 "network: header Hostname is 'debian (no domain)' but netcfg/hostname is 'ozo-lab-debian13'"
new_case p13-forced-hostname-not-a-lab-file "$LAB" other.cfg
sub "# Preseed for the OZO Linux Lab Debian VM" "# Preseed for a Debian VM"
sub_all "ozo-lab-debian13" "web01"
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
# ZFS from contrib with DKMS (lab improvements plan): kernel headers, the contrib component and the ARC cap
new_case z01-zfs-no-headers "$LAB"
sub " linux-headers-amd64 zfs-dkms" " zfs-dkms"
expect 1 "zfs: pkgsel/include has zfs-dkms but not linux-headers-amd64"
new_case z02-zfs-no-contrib "$LAB"
sub "d-i apt-setup/contrib boolean true" "d-i apt-setup/contrib boolean false"
expect 1 "zfs: pkgsel/include has zfs-dkms, which is in contrib, but apt-setup/contrib is 'false'"
new_case z03-zfs-no-arc-cap "$LAB"
sub "        echo 'options zfs zfs_arc_max=536870912'; \\\n" ""
expect 1 "zfs: late_command doesn't echo 'options zfs zfs_arc_max=<bytes>'"
new_case z04-zfs-arc-zero "$LAB"
sub "zfs_arc_max=536870912" "zfs_arc_max=0"
expect 1 "zfs: late_command doesn't echo 'options zfs zfs_arc_max=<bytes>'"
new_case z05-zfs-cap-in-other-file "$LAB"
sub "} > /target/etc/modprobe.d/zfs.conf" "} > /target/etc/modprobe.d/other.conf"
expect 1 "zfs: late_command doesn't echo 'options zfs zfs_arc_max=<bytes>'"
new_case z06-zfsutils-only-no-headers "$LAB"
sub " linux-headers-amd64 zfs-dkms zfsutils-linux" " zfsutils-linux"
expect 1 "zfs: pkgsel/include has zfsutils-linux but not linux-headers-amd64"
new_case z07-zfs-arc-zero-appended "$LAB"
sub "    } > /target/etc/modprobe.d/zfs.conf; \\\n" "    } > /target/etc/modprobe.d/zfs.conf; \\\n    echo 'options zfs zfs_arc_max=0' >> /target/etc/modprobe.d/zfs.conf; \\\n"
expect 1 "zfs: late_command doesn't echo 'options zfs zfs_arc_max=<bytes>'" "(got '0')"
new_case z08-zfs-arc-zero-later-file "$LAB"
sub "    } > /target/etc/modprobe.d/zfs.conf; \\\n" "    } > /target/etc/modprobe.d/zfs.conf; \\\n    echo 'options zfs zfs_arc_max=0' > /target/etc/modprobe.d/zz-other.conf; \\\n"
expect 1 "zfs: late_command doesn't echo 'options zfs zfs_arc_max=<bytes>'" "(got '0')"
# ZFS gaps from Contesta's rerun: installs in late_command or with an architecture, the ARC floor,
# the kernel command line, and modprobe.d changed outside the echo writes (P16, P18, P19, P22, P23, P29)
new_case z09-zfs-late-apt-get-no-headers "$LAB"
sub " linux-headers-amd64 zfs-dkms zfsutils-linux" ""
sub "    in-target update-initramfs -u; \\\n" "    in-target apt-get -y install zfsutils-linux; \\\n    in-target update-initramfs -u; \\\n"
expect 1 "zfs: pkgsel/include has zfsutils-linux but not linux-headers-amd64"
new_case z10-zfsutils-with-arch-no-headers "$LAB"
sub " linux-headers-amd64 zfs-dkms zfsutils-linux" " zfsutils-linux:amd64"
expect 1 "zfs: pkgsel/include has zfsutils-linux but not linux-headers-amd64"
new_case z11-zfs-arc-below-floor "$LAB"
sub "zfs_arc_max=536870912" "zfs_arc_max=1"
expect 1 "zfs: late_command doesn't echo 'options zfs zfs_arc_max=<bytes>'" "(got '1')"
new_case z12-zfs-arc-on-kernel-line "$LAB"
sub "zfs-dkms zfs-dkms/note-incompatible-licenses note\n" "zfs-dkms zfs-dkms/note-incompatible-licenses note\nd-i debian-installer/add-kernel-opts string zfs.zfs_arc_max=0\n"
expect 1 "zfs: the kernel command line sets zfs.zfs_arc_max=0"
new_case z13-zfs-printf-later-file "$LAB"
sub "    in-target update-initramfs -u; \\\n" "    printf '%s' 'options zfs zfs_arc_max=0' > /target/etc/modprobe.d/zz-other.conf; \\\n    in-target update-initramfs -u; \\\n"
expect 1 "zfs: preseed/late_command runs 'printf %s options zfs zfs_arc_max=0' on modprobe.d"
new_case z14-zfs-tee-later-file "$LAB"
sub "    in-target update-initramfs -u; \\\n" "    echo 'options zfs zfs_arc_max=0' | tee /target/etc/modprobe.d/zz-other.conf; \\\n    in-target update-initramfs -u; \\\n"
expect 1 "zfs: preseed/late_command runs 'tee /target/etc/modprobe.d/zz-other.conf' on modprobe.d"
new_case z15-zfs-cap-removed "$LAB"
sub "    in-target update-initramfs -u; \\\n" "    rm -f /target/etc/modprobe.d/zfs.conf; \\\n    in-target update-initramfs -u; \\\n"
expect 1 "zfs: preseed/late_command runs 'rm -f /target/etc/modprobe.d/zfs.conf' on modprobe.d"
new_case p12-no-zfs "$LAB"
sub " linux-headers-amd64 zfs-dkms zfsutils-linux" ""
sub "        echo 'options zfs zfs_arc_max=536870912'; \\\n" ""
expect 0 "SUMMARY: all checks passed for 1 preseed(s)."
# The guard may reach /sys only through literal absolute /sys/ paths, which the test redirects to its fake /sys
new_case d22-guard-cd "$LAB"
sub "    size=\$(cat \"/sys/block/\$1/size" "    cd /sys || exit 1; size=\$(cat \"/sys/block/\$1/size"
expect 1 "disk: the guard in partman/early_command changes directory with 'cd'"
new_case d23-guard-bare-sys "$LAB"
sub "    size=\$(cat \"/sys/block/\$1/size" "    d=/sys; test -d \"\$d\"; size=\$(cat \"/sys/block/\$1/size"
expect 1 "disk: the guard in partman/early_command names sys other than in a literal absolute /sys/ path"
new_case d24-guard-dot-sys "$LAB"
sub "    size=\$(cat \"/sys/block/\$1/size" "    cat /./sys/block/sdb/size >/dev/null 2>&1; size=\$(cat \"/sys/block/\$1/size"
expect 1 "disk: the guard in partman/early_command names sys other than in a literal absolute /sys/ path"
new_case d25-guard-relative-sys "$LAB"
sub "    size=\$(cat \"/sys/block/\$1/size" "    cat sys/block/sdb/size >/dev/null 2>&1; size=\$(cat \"/sys/block/\$1/size"
expect 1 "disk: the guard in partman/early_command names sys other than in a literal absolute /sys/ path"
# Discovery: upper-case extension, symbolic link and subfolder
new_case f01-uppercase-extension "$LAB" x.CFG
sub "; \\\n    in-target chage -d 0 root" ""
expect 1 "FAIL x.CFG: $POLICY_ROOT"
new_case f02-symbolic-link "$LAB" real.txt
sub "; \\\n    in-target chage -d 0 root" ""
ln -s real.txt "$CASE_DIR/link.cfg"
expect 1 "FAIL link.cfg: $POLICY_ROOT"
new_case f03-subfolder "$LAB"
mkdir -p "$CASE_DIR/sub"
mv "$CASE_FILE" "$CASE_DIR/sub/x.cfg"
sub "; \\\n    in-target chage -d 0 root" "" "$CASE_DIR/sub/x.cfg"
expect 1 "FAIL sub/x.cfg: $POLICY_ROOT"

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
