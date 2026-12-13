#!/bin/sh
# Test suite for the OZO Linux Lab's AlmaLinux kickstart.
#
# For every *.cfg kickstart in Builds/AlmaLinux (found automatically, so a new
# file can't skip the tests), this script:
#   1. takes the ksvalidator version from the file's "# Version : RHELn"
#      header, and fails if it's missing, if the url line gives no release
#      (cdrom and other install sources aren't supported), or if the url or
#      any repo line is for a different release;
#   2. runs "ksvalidator -e -v <version>" (deprecations count as errors);
#   3. runs shellcheck on each extracted shell script section (%post etc.);
#   4. runs the policy and regression checks in kscheck.py, which
#      reads the shell sections with a small tokenizer and fails closed on
#      any it can't follow:
#      - every account with a password is expired with a top-level
#        "chage -d 0" in a bash or sh chroot %post with --erroronfail; the
#        chage is the last command or comes after "set -e" with no "set +e"
#        at any depth in between; no exit comes before it; and no later
#        command changes passwords or ageing, touches /etc/shadow or runs
#        code the checks can't read (but for root's lock and un-expiry in
#        the key section, below);
#      - every shell %post with more than one command has "set -e" on from
#        the start, and never turns it off;
#      - no script sets, removes or unlocks a password (chpasswd, newusers,
#        "passwd --stdin", "passwd -d", "passwd -u", "useradd -p",
#        "usermod -p", "usermod -U");
#      - no script runs eval, source, ".", alias or trap, anywhere, because
#        the checks can't follow them;
#      - install URLs use HTTPS; the AppStream repo points at AppStream;
#        no "firewall-offline-cmd --permanent" or "firewall-cmd" in %post;
#        no duplicate "services" or "network" lines;
#      - LF line endings (a CR would reach the %post interpreter);
#      - a lab file's header names no web server to boot from (a guest's
#        header URL must be its published URL);
#      - no script sets dnf-automatic's reboot to when-changed or
#        when-needed;
#      - a guest (any file that isn't a lab file) with its own partitions
#        has "reqpart" and no fixed /boot/efi, efi or biosboot partition,
#        so it installs on BIOS and UEFI guests alike;
#      - for lab files only (a file name or header URL starting with
#        ozo-linux-lab-, or a first header line naming the OZO Linux Lab):
#        - the human's values, pinned by file name in LAB_PINS (a lab file
#          with no entry fails); for ozo-linux-lab-almalinux-10-vm.cfg, the
#          static network 172.16.1.3/24, gateway 172.16.1.1 and DNS 1.1.1.1
#          in the header, the network line and any GRUB line in the header,
#          and the host name ozo-lab-alma10 in the header and the network
#          line;
#        - the OS only on the disk the guard chose, which no other line
#          names, and a header "OS disk : SCSI LUN 0, at least N GiB" no
#          smaller than the partition layout;
#        - a %pre --erroronfail guard that lets only a Hyper-V virtual
#          machine with one disk at SCSI LUN 0, of at least N GiB, install,
#          whatever the disk's name. It's run under sh on a fake machine, as
#          nobody, with a minimal PATH, a time limit, and no network where
#          unshare works; it may run no command by path and hide no "not
#          found". It must refuse a missing disk, two of them, a 10 GiB one
#          or one a sector under N GiB; any other SMBIOS vendor or product
#          name; a missing SSH public key when the boot line has
#          ozo.rootkey=1; and a damaged key. To refuse, it shows a message
#          with the right reason on console 9 and waits for good, even if
#          sleep fails, and logs no disk. When it lets an install through,
#          it logs "ozo-guard: The OS disk is /dev/<name>, ..." on standard
#          error, naming the disk it chose, only once /tmp/ozo-disk.cfg is
#          written, and still exits 0 if standard error is full or closed.
#          Before it lists the disks, it runs "udevadm settle --timeout=N"
#          (N above 0) at the top level, in the foreground, without -E or
#          --exit-if-exists and not behind && or ||; a udevadm that fails or
#          is missing changes nothing;
#        - no other script that runs before the disks are partitioned;
#        - a %post --nochroot section that adds the ISO's SSH public key, if
#          it has one, to root's authorized_keys after root's password is
#          expired, logs its fingerprint, and fails for a damaged key;
#          once the key is written and checked (authorized_keys must end
#          with the ISO's keys), "chroot /mnt/sysroot usermod -p '!' root"
#          and then "chroot /mnt/sysroot chage -d -1 root", the only
#          password commands allowed after the expiry, each once, as plain
#          statements of the key branch after that check. Run on a fake
#          shadow file, root's password must end locked and not expired
#          with a key, and still expired with none, a damaged key, an
#          authorized_keys that can't be written, an append that stores
#          only the first key, or a lock that fails; and no public key in
#          the kickstart itself;
#        - every script section in bash or sh, so the SSH and update checks
#          can read it;
#        - the main %post expiring root's password and writing the sshd
#          drop-in before any command that could fail;
#        - an sshd drop-in, read before 50-redhat.conf, with
#          PermitRootLogin prohibit-password, PasswordAuthentication no and
#          KbdInteractiveAuthentication no, and nothing else changing the
#          SSH configuration;
#        - dnf-automatic installed, enabled with dnf-automatic.timer, and
#          configured with apply_updates = yes, upgrade_type = default and
#          reboot = never, and nothing else changing it;
#        - the hardware clock in UTC; and, when they're installed, MariaDB
#          bound to localhost and ZFS with its ARC capped and its module
#          loaded at boot;
#        - pinned downloads: no package installed from a URL, zfs-release
#          checked against its SHA-256, the zfs-kmod repository's metadata
#          signature checked, and git clones only through clone_pinned.
# Kickstarts are found by name, *.cfg in any case, including symbolic links.
# When no folder is given, it then runs self-test.sh, which checks that the
# suite catches broken copies of the kickstart.
# It prints a summary, and exits 0 if everything passes, 1 if anything fails
# (including a self-test that fails or ends early) or no *.cfg file is found,
# and 2 if a required tool is missing.
#
# Requirements (EL10): pykickstart (dnf install pykickstart) and ShellCheck
# (from EPEL: dnf install epel-release && dnf install ShellCheck).
#
# Run from the repo root, inside the WSL distro AlmaLinux-10 or any EL host:
#   sh Tests/Linux/AlmaLinux/run-tests.sh
# Run from Windows, with the Debian suite, with the PowerShell wrapper:
#   pwsh -NoProfile -File .\Tests\Invoke-LinuxTests.ps1
# An optional argument tests the *.cfg files in another directory instead,
# without the self-test:
#   sh Tests/Linux/AlmaLinux/run-tests.sh /path/to/kickstarts

# main function; holds the whole script, so the shell reads all of it before it runs any, and a change to the file during a run can't cut the run short. Its body isn't indented, because some of its strings span lines
main() {
# Treat unset variables as errors
set -u

# Set paths; test Builds/AlmaLinux unless a directory is given
TESTS_DIR=$(cd "$(dirname "$0")" && pwd) || exit 2
REPO_DIR=$(dirname "$(dirname "$(dirname "$TESTS_DIR")")")
TARGET_DIR=${1:-$REPO_DIR/Builds/AlmaLinux}
KSCHECK="$TESTS_DIR/kscheck.py"

# Iterate over the required tools; check them before testing anything
for tool in ksvalidator shellcheck python3; do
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

# fail function; record a failure (usage: fail <file> <check>)
fail() {
    echo "FAIL $1: $2" >> "$FAILURES"
    echo "  FAIL: $2"
}

# Find every kickstart (files and symbolic links, *.cfg in any case), skipping .git
find "$TARGET_DIR" -name .git -prune -o \( -type f -o -type l \) -iname '*.cfg' -print | sort > "$FILES"
# Determine if no kickstarts were found
if [ ! -s "$FILES" ]; then
    # No kickstarts found; report it and exit 1
    echo "ERROR: no *.cfg files found under $TARGET_DIR" >&2
    exit 1
fi

# Control variable; counts the kickstarts tested
COUNT=0
# Iterate over the kickstarts; run the four checks on each
while IFS= read -r file; do
    COUNT=$((COUNT + 1))
    name=${file#"$TARGET_DIR"/}
    echo "== $name"

    # 1. Determine if the header gives no valid version
    if ! version=$(python3 -I "$KSCHECK" version "$file" 2>"$WORK_DIR/err"); then
        # Version is missing or wrong; record it and skip this file's other checks
        fail "$name" "version: $(cat "$WORK_DIR/err")"
        continue
    fi
    echo "  version: $version"

    # 2. Determine if ksvalidator accepts the file; it leaves a copy (tmp*-ks.cfg) in TMPDIR each time, so use the work directory
    if TMPDIR="$WORK_DIR" ksvalidator -e -v "$version" "$file" > "$WORK_DIR/out" 2>&1; then
        # File is valid; report it
        echo "  ok: ksvalidator -e -v $version"
    else
        # File is invalid; record it and carry on, because the other checks still parse the file, skipping the error
        fail "$name" "ksvalidator -e -v $version: $(grep -v -e '^$' -e '^Checking kickstart file' "$WORK_DIR/out" | tr '\n' ' ')"
    fi

    # 3. Determine if the shell script sections can't be extracted
    scripts_dir="$WORK_DIR/scripts-$COUNT"
    mkdir "$scripts_dir"
    if ! python3 -I "$KSCHECK" extract "$version" "$file" "$scripts_dir" > "$WORK_DIR/scripts"; then
        # Extraction failed; record it
        fail "$name" "could not extract the script sections"
    fi
    # Iterate over the extracted sections; run shellcheck on each shell script
    while read -r shell script; do
        section=${script##*/}
        # Determine if the section is not a shell script
        if [ "$shell" = "skip" ]; then
            # Section is not a shell script; skip it
            echo "  skip: $section (not a shell script)"
        # ElseIf determine if shellcheck passes
        elif shellcheck -s "$shell" "$script" > "$WORK_DIR/out" 2>&1; then
            # Shellcheck passes; report it
            echo "  ok: shellcheck -s $shell $section"
        else
            # Shellcheck fails; show its output and record the failure
            cat "$WORK_DIR/out"
            fail "$name" "shellcheck -s $shell $section"
        fi
    done < "$WORK_DIR/scripts"

    # 4. Determine if the policy and regression checks pass
    if python3 -I "$KSCHECK" lint "$version" "$file" > "$WORK_DIR/out" 2>&1; then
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

# Determine if Builds/AlmaLinux is being tested (no folder given)
if [ $# -eq 0 ]; then
    # Builds/AlmaLinux is being tested; print a blank line and run the self-test too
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
    echo "SUMMARY: $(wc -l < "$FAILURES") failure(s) in $COUNT kickstart(s):"
    cat "$FAILURES"
    exit 1
fi
# All checks passed; print the summary and exit 0
echo "SUMMARY: all checks passed for $COUNT kickstart(s)."
exit 0
}

# Run main, and exit on the same line, so nothing after it is ever read (ShellCheck: main always exits, so the exit is only a safeguard)
# shellcheck disable=SC2317
{ main "$@"; exit; }
