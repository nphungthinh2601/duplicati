#!/bin/bash
# A destination folder that the user may not enter, and a connection that is lost once, on a real OpenSSH server
set -uo pipefail
CLI=$1; HERE=$(cd "$(dirname "$0")" && pwd)
apt-get -qq install -y openssh-server > /dev/null; ssh -V
useradd -m -s /bin/bash lab; echo lab:password | chpasswd; mkdir -p /run/sshd /srv/lab; chmod 755 /srv/lab
install -m 755 "$HERE/sftp-cut.py" /usr/local/bin/sftp-cut
ssh-keygen -q -t ed25519 -N '' -f /tmp/hostkey
printf 'Port 2222\nHostKey /tmp/hostkey\nPasswordAuthentication yes\nUsePAM no\nMaxStartups 100\nPidFile none\nSubsystem sftp /usr/local/bin/sftp-cut\n' > /tmp/sshd_config
/usr/sbin/sshd -f /tmp/sshd_config -E /tmp/sshd.log
W=$(mktemp -d); mkdir "$W/source"; for i in 1 2 3; do head -c 100K /dev/urandom > "$W/source/$i.bin"; done
url() { echo "ssh://localhost:2222//srv/lab/$1?auth-username=lab&auth-password=password&ssh-accept-any-fingerprints=true"; }
folder() { mkdir -p "/srv/lab/$1"; chown lab "/srv/lab/$1"; }
close() { chown root "/srv/lab/$1"; chmod 700 "/srv/lab/$1"; }
cli() { dotnet "$CLI" "$1" "$(url "$2")" "${@:3}" --dbpath="$W/$2.sqlite" --no-encryption; }
# name, then the command: prints the exit code, the seconds and the messages
timed() {
  local name=$1 start=$(date +%s%N) rc; shift
  "$@" > "$W/$name.out" 2>&1; rc=$?
  { echo "RESULT $name: exit $rc, $(( ($(date +%s%N) - start) / 100000000 ))e-1 s"
    grep -iE 'denied|folder|error|fail|closed|aborted|=>' "$W/$name.out" | grep -vE '^ +at ' | cut -c1-240 | sort -u | head -5 | sed 's/^/    /'; } > "$W/$name.res"
}
kept() { cli backup "$1" "$W/source/" > /dev/null 2>&1; }

folder b-denied; close b-denied
folder b-denied0; close b-denied0
folder b-sound
for r in r-denied r-sound rr-cut0 rr-cut rr-sound; do folder $r; kept $r & done; wait
close r-denied
for t in t-cut0 t-cut t-sound; do folder $t; done
touch /tmp/cut-t-cut0 /tmp/cut-t-cut; chown lab /tmp/cut-*; chmod 1777 /tmp

timed backup-sound cli backup b-sound "$W/source/" &
timed backup-denied cli backup b-denied "$W/source/" &
timed backup-denied-retries0 cli backup b-denied0 "$W/source/" --number-of-retries=0 &
timed restore-sound cli restore r-sound '*' --restore-path="$W/out-sound" &
timed restore-denied cli restore r-denied '*' --restore-path="$W/out-denied" &
timed restore-to-ssh-sound cli restore rr-sound '*' --restore-path="@$(url t-sound)" &
timed restore-to-ssh-cut cli restore rr-cut '*' --restore-path="@$(url t-cut)" &
timed restore-to-ssh-cut-retries0 cli restore rr-cut0 '*' --restore-path="@$(url t-cut0)" --number-of-retries=0 &
wait
cat "$W"/*.res
for t in t-sound t-cut t-cut0; do echo "files in $t: $(find /srv/lab/$t -type f | wc -l) of 3, cut used: $([ -e /tmp/cut-$t ] && echo no || echo yes)"; done
echo "--- sshd"; grep -vE 'Accepted|Server listening' /tmp/sshd.log | sort | uniq -c | head
pkill -f /tmp/sshd_config || true
