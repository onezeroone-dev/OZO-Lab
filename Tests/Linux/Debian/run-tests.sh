#!/bin/sh
# Test suite for the OZO Linux Lab's Debian preseed.
#
# For every *.cfg preseed in Builds/Debian (found automatically, so a new file
# can't skip the tests), this script:
#   1. takes the Debian release from the file's "# Version : Debian N
#      (codename)" header, and fails if it's missing, unknown, or doesn't
#      match the mirror/suite setting;
#   2. runs "debconf-set-selections --checkonly" (any warning, such as an
#      unknown type, counts as a failure);
#   3. runs shellcheck on each shell command setting (preseed/early_command,
#      partman/early_command, preseed/late_command, and
#      preseed/include_command, which step 4 always fails);
#   4. runs the policy and regression checks in pscheck.py:
#      - syntax the Debian installer's parser reads differently from
#        debconf's (indented comments, comments or blank lines inside a
#        continued setting, stray backslashes, the glob characters * ? [),
#        CRLF line endings, and questions set twice;
#      - shell: each command setting is something its small shell reader
#        can follow; case, here-documents, function definitions, eval, ".",
#        source, alias, trap, unbalanced keywords and redirections to a file
#        name worked out at run time fail, because the checks can't vouch
#        for them;
#      - no preseed/include, preseed/include_command or preseed/run, because
#        the files they load are never checked;
#      - the human's requirements, pinned per file name in REQUIREMENTS
#        (for the lab VM: static 172.16.1.4/255.255.255.0, gateway
#        172.16.1.1, name server 1.1.1.1, host name ozo-lab-debian13,
#        and no disk name), so a change made consistently everywhere still
#        fails; a lab file (a file name or header URL starting with
#        ozo-linux-lab-, or a first header line naming the OZO Linux Lab)
#        with no entry fails;
#      - every account with a password is expired with a top-level
#        "in-target chage -d 0 <account>" in preseed/late_command that is
#        the last command or comes after a top-level "set -e" ("-d0",
#        "--lastday 0" count too; "set -- -e" doesn't); no "set +e" (at any
#        depth, "command set +e" included), exit, return or exec comes
#        before it; no command after it has a word naming a password or
#        ageing command (passwd, chage, chpasswd, chgpasswd, usermod,
#        useradd, newusers and the like), even through xargs, timeout or
#        runuser, but for root's lock and un-expiry in the key block (below);
#        no command sets, removes or unlocks a password (chpasswd,
#        newusers, "passwd --stdin", "passwd -d", "passwd -u",
#        "usermod -p", "usermod -U", "useradd -p"); and each password
#        matches its "-again" copy; and for lab files only, root's chage
#        comes straight after "set -e", so no failed step can come first;
#      - HTTPS for the mirror and every URL;
#      - the header names no web server to boot from, because the preseed is
#        built into an ISO; the static address, mask, gateway and name
#        servers are valid and agree with the header, and so do
#        netcfg/get_hostname and a host name forced with netcfg/hostname;
#      - automatic partitioning is set up, and nothing but the guard names
#        the disk for it or for the boot loader:
#        - a partman/early_command disk guard that lets a disk of the
#          header's minimum size through, and stops for a missing disk, a
#          10 GiB one, one a sector under that minimum, and two disks at
#          SCSI LUN 0. It must choose the disk at LUN 0 whatever its name,
#          and choose none on a machine it refuses. It's run against a fake
#          /sys, as nobody when the suite runs as root, with a minimal
#          PATH, a time limit, and no network where unshare works; it may
#          run no command by path, or one the shell can't find;
#        - for lab files only, no preseed/early_command, which could replace
#          the guard unseen;
#        - for lab files only, that guard must also stop on any computer
#          whose SMBIOS vendor and product name aren't a Hyper-V virtual
#          machine's, and for ozo.rootkey=1 on the boot line with no SSH
#          public key on the ISO. Whenever it stops, it must show a message
#          with the right reason on console 9, take back the answers that
#          let partitioning run unasked, and wait for good, even if sleep
#          or debconf-set fails, and log no disk. When it lets an install
#          through, it must log "The OS disk is /dev/<name>, ..." once, with
#          "logger -t ozo-guard", naming the disk it chose, and carry on if
#          logger fails; and log it only once both debconf-set calls have
#          worked. Before it lists the disks, it must run "udevadm settle
#          --timeout=N" (N above 0) at the top level, in the foreground,
#          without -E or --exit-if-exists and not behind && or ||; a udevadm
#          that fails or is missing must change nothing;
#        - a numeric partman-auto-lvm/guided_size is at least the total of
#          the recipe's logical volumes, and one that fills the volume
#          group ("max", 100% or none) fails when the last volume has a
#          maximum, because partman would ignore it;
#        - the recipe's minimum sizes fit the header's minimum disk, and
#          guided_size fits its volume group;
#        - no command setting but the guard runs debconf-set or
#          debconf-set-selections and names partman-auto/disk or
#          grub-installer/bootdev;
#      - nothing touches SSH or APT configuration except the echo writes
#        the checks read, "mkdir -p" of sshd_config.d and a chmod (not
#        group- or world-writable) of a file those writes made; nothing
#        writes /etc/apt/apt.conf; paths are normalised (// and /./) first;
#      - for lab files only, a late_command block that adds the ISO's SSH
#        public key, if it has one, to root's authorized_keys after root's
#        password is expired, logs its fingerprint, and fails for a damaged
#        key; once the key is written and checked (authorized_keys must end
#        with the ISO's keys), "chroot /target usermod -p '!' root" and then
#        "chroot /target chage -d -1 root", the only password commands
#        allowed after the expiry, each once, as plain statements of the key
#        block's then-part after that check. Run on a fake shadow file,
#        root's password must end locked and not expired with a key, and
#        still expired with none, a damaged key, an authorized_keys that
#        can't be written, an append that stores only the first key, or a
#        lock that fails; and no public key in the preseed itself;
#      - SSH: openssh-server preseeded to keys-only, and a late_command
#        drop-in with PermitRootLogin prohibit-password (its old name
#        without-password, or no), PasswordAuthentication no and
#        KbdInteractiveAuthentication no (ChallengeResponseAuthentication
#        counts as the latter), and no Match or Include;
#      - automatic updates: unattended-upgrades is installed and turned
#        on; a late_command APT file, read after the package's own
#        (52... or later), sets Update-Package-Lists and Unattended-Upgrade
#        to "1", Automatic-Reboot to "false", and Origins-Pattern entries
#        for the release, its -security and its -updates suites; keys are
#        compared without regard to case, unknown keys and forms fail, and
#        any Automatic-Reboot value but false or 0 anywhere counts as on;
#        and no command names unattended-upgrades or the apt-daily units
#        (systemctl disable or mask, apt-get purge);
#      - no firewall-cmd, no "firewall-offline-cmd --permanent", and
#        firewall-offline-cmd only through in-target;
#      - zfs-dkms comes with linux-headers-amd64 and the contrib component,
#        and late_command caps the ARC in /target/etc/modprobe.d/zfs.conf.
# Preseeds are found by name, *.cfg in any case, including symbolic links.
# When no folder is given, it then runs self-test.sh, which checks that the
# suite catches broken copies of the preseed.
# It prints a summary, and exits 0 if everything passes, 1 if anything fails
# (including a self-test that fails or ends early) or no *.cfg file is found,
# and 2 if a required tool is missing.
#
# Requirements (Debian 13): debconf (installed on every Debian system),
# ShellCheck and Python 3:
#   apt install shellcheck python3
#
# debconf-set-selections gets a private database in the work directory, so
# parallel runs and apt in the same distro don't collide.
#
# Run from the repo root, inside the WSL distro Debian or any Debian host:
#   sh Tests/Linux/Debian/run-tests.sh
# Run from Windows, with the AlmaLinux suite, with the PowerShell wrapper:
#   pwsh -NoProfile -File .\Tests\Invoke-LinuxTests.ps1
# An optional argument tests the *.cfg files in another directory instead,
# without the self-test:
#   sh Tests/Linux/Debian/run-tests.sh /path/to/preseeds

# main function; holds the whole script, so the shell reads all of it before it runs any, and a change to the file during a run can't cut the run short. Its body isn't indented, because some of its strings span lines
main() {
# Treat unset variables as errors
set -u

# Set paths; test Builds/Debian unless a directory is given
TESTS_DIR=$(cd "$(dirname "$0")" && pwd) || exit 2
REPO_DIR=$(dirname "$(dirname "$(dirname "$TESTS_DIR")")")
TARGET_DIR=${1:-$REPO_DIR/Builds/Debian}
PSCHECK="$TESTS_DIR/pscheck.py"

# Iterate over the required tools; check them before testing anything
for tool in debconf-set-selections shellcheck python3; do
    # Determine if the tool is missing
    if ! command -v "$tool" >/dev/null 2>&1; then
        # Tool is missing; report it and exit 2
        echo "ERROR: '$tool' not found; see the requirements at the top of $0" >&2
        exit 2
    fi
done

# Create a work directory, removed on exit, for the failure and file lists
WORK_DIR=$(mktemp -d) || exit 2
trap 'rm -rf "$WORK_DIR"' EXIT
FAILURES="$WORK_DIR/failures"
: > "$FAILURES"
FILES="$WORK_DIR/files"

# Give debconf-set-selections a private, empty database in the work directory.
# Without it, every run locks the system's /var/cache/debconf/config.dat, so
# parallel runs (or apt in the same distro) make it fail with no message.
mkdir "$WORK_DIR/debconf"
cat > "$WORK_DIR/debconf/debconf.conf" <<EOF
Config: configdb
Templates: templatedb

Name: configdb
Driver: File
Filename: $WORK_DIR/debconf/config.dat

Name: templatedb
Driver: File
Mode: 644
Filename: $WORK_DIR/debconf/templates.dat
EOF

# fail function; record a failure (usage: fail <file> <check>)
fail() {
    echo "FAIL $1: $2" >> "$FAILURES"
    echo "  FAIL: $2"
}

# Find every preseed (files and symbolic links, *.cfg in any case), skipping .git
find "$TARGET_DIR" -name .git -prune -o \( -type f -o -type l \) -iname '*.cfg' -print | sort > "$FILES"
# Determine if no preseeds were found
if [ ! -s "$FILES" ]; then
    # No preseeds found; report it and exit 1
    echo "ERROR: no *.cfg files found under $TARGET_DIR" >&2
    exit 1
fi

# Control variable; counts the preseeds tested
COUNT=0
# Iterate over the preseeds; run the four checks on each
while IFS= read -r file; do
    COUNT=$((COUNT + 1))
    name=${file#"$TARGET_DIR"/}
    echo "== $name"

    # 1. Determine if the header gives no valid release
    if ! codename=$(python3 -I "$PSCHECK" version "$file" 2>"$WORK_DIR/err"); then
        # Release is missing or wrong; record it and skip this file's other checks
        fail "$name" "version: $(cat "$WORK_DIR/err")"
        continue
    fi
    echo "  release: $codename"

    # 2. Determine if debconf-set-selections accepts the file without warnings
    if DEBCONF_SYSTEMRC="$WORK_DIR/debconf/debconf.conf" debconf-set-selections --checkonly "$file" > "$WORK_DIR/out" 2>&1 && [ ! -s "$WORK_DIR/out" ]; then
        # File is valid; report it
        echo "  ok: debconf-set-selections --checkonly"
    # ElseIf determine if it failed without saying why
    elif [ ! -s "$WORK_DIR/out" ]; then
        # No output; record the failure anyway
        fail "$name" "debconf-set-selections --checkonly failed with no output"
    else
        # File is invalid or gave warnings; record it and carry on
        fail "$name" "debconf-set-selections --checkonly: $(tr '\n' ' ' < "$WORK_DIR/out")"
    fi

    # 3. Determine if the shell command settings can't be extracted
    scripts_dir="$WORK_DIR/scripts-$COUNT"
    mkdir "$scripts_dir"
    if ! python3 -I "$PSCHECK" extract "$file" "$scripts_dir" > "$WORK_DIR/scripts"; then
        # Extraction failed; record it
        fail "$name" "could not extract the shell command settings"
    fi
    # Iterate over the extracted settings; run shellcheck on each
    while read -r shell script; do
        setting=${script##*/}
        # Determine if shellcheck passes
        if shellcheck -s "$shell" "$script" > "$WORK_DIR/out" 2>&1; then
            # Shellcheck passes; report it
            echo "  ok: shellcheck -s $shell $setting"
        else
            # Shellcheck fails; show its output and record the failure
            cat "$WORK_DIR/out"
            fail "$name" "shellcheck -s $shell $setting"
        fi
    done < "$WORK_DIR/scripts"

    # 4. Determine if the policy and regression checks pass
    if python3 -I "$PSCHECK" lint "$file" > "$WORK_DIR/out" 2>&1; then
        # Checks pass; report it
        echo "  ok: policy and regression checks"
    # ElseIf determine if the checks failed without saying why
    elif [ ! -s "$WORK_DIR/out" ]; then
        # No output; record the failure anyway
        fail "$name" "policy and regression checks failed with no output"
    else
        # Checks fail; iterate over the output and record each line as a failure
        while IFS= read -r line; do
            fail "$name" "$line"
        done < "$WORK_DIR/out"
    fi
done < "$FILES"

# Determine if the repo itself is being tested (no folder given)
if [ $# -eq 0 ]; then
    # Repo is being tested; print a blank line and run the self-test too
    echo
    # Run the self-test and keep a copy of its output; its exit code goes to a file, because the pipe hides it
    { sh "$TESTS_DIR/self-test.sh" 2>&1; echo "$?" > "$WORK_DIR/self-test.code"; } | tee "$WORK_DIR/self-test.log"
    # Determine if the self-test failed
    if [ "$(cat "$WORK_DIR/self-test.code")" != "0" ]; then
        # Self-test failed; record it
        echo "FAIL self-test.sh: the suite doesn't catch everything it should; see its output above" >> "$FAILURES"
    # ElseIf determine if it ended without saying that every case passed
    elif ! grep -q '^SELF-TEST: all [1-9][0-9]* case(s) passed[.]$' "$WORK_DIR/self-test.log"; then
        # Self-test ended early; record it
        echo "FAIL self-test.sh: it exited 0 without saying that all its cases passed, so it ended early" >> "$FAILURES"
    fi
fi

# Print a blank line before the summary
echo
# Determine if any check failed
if [ -s "$FAILURES" ]; then
    # A check failed; print the failures and exit 1
    echo "SUMMARY: $(wc -l < "$FAILURES") failure(s) in $COUNT preseed(s):"
    cat "$FAILURES"
    exit 1
fi
# All checks passed; print the summary and exit 0
echo "SUMMARY: all checks passed for $COUNT preseed(s)."
exit 0
}

# Run main, and exit on the same line, so nothing after it is ever read (ShellCheck: main always exits, so the exit is only a safeguard)
# shellcheck disable=SC2317
{ main "$@"; exit; }
