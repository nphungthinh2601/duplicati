#!/bin/bash
# A Samba server that is paused while a volume is uploaded
set -euo pipefail
CLI=$1; W=$(mktemp -d); cd "$W"; mkdir share source ctx; chmod 777 share
cat > ctx/Dockerfile <<'D'
FROM alpine:3
RUN apk add --no-cache samba && adduser -D user && printf 'password\npassword\n' | smbpasswd -a -s user
RUN printf '[global]\nserver role = standalone server\n[share]\npath = /share\nread only = no\nforce user = root\n' > /etc/samba/smb.conf
CMD ["smbd", "--foreground", "--no-process-group", "--debug-stdout"]
D
docker build -q -t cr-samba ctx; docker run -d --name samba -p 445:445 -v "$W/share:/share" cr-samba > /dev/null; sleep 3
docker exec samba smbd --version
head -c 120M /dev/urandom > source/data.bin
run() { dotnet "$CLI" "$1" "smb://localhost/share?auth-username=user&auth-password=password" "${@:2}" --dbpath="$W/db.sqlite" --no-encryption --read-write-timeout=10s --number-of-retries=5 --retry-delay=5s; }
run backup "$W/source/" --dblock-size=50MB --throttle-upload=5MB --asynchronous-concurrent-upload-limit=1 --log-file="$W/log.txt" --log-file-log-level=Retry > backup.out 2>&1 & PID=$!
until [ -n "$(find share -size +8M)" ]; do sleep 0.2; done
date -u '+%H:%M:%S paused'; docker pause samba > /dev/null
sleep 25
date -u '+%H:%M:%S continued'; docker unpause samba > /dev/null
START=$(date +%s); wait $PID && RC=0 || RC=$?
echo "backup exit code $RC, $(( $(date +%s) - START )) s after the server continued"
echo "--- log"; grep -vE '^ +at ' log.txt | cut -c1-260 | head -40
echo "--- remote files"; ls -l share | awk '{print $5, $9}'
run test all --console-log-level=Warning 2>&1 | tail -5
docker logs samba 2>&1 | tail -5
