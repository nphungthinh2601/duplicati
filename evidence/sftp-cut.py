#!/usr/bin/python3
"""Stands in for sftp-server. While /tmp/cut-<folder> exists, the first request that names the folder ends the connection."""
import os, signal, struct, subprocess, sys, threading
server = subprocess.Popen(["/usr/lib/openssh/sftp-server"], stdin=subprocess.PIPE)
def read(n):
    data = b""
    while len(data) < n:
        part = os.read(0, n - len(data))
        if not part:
            server.stdin.close(); sys.exit(server.wait())
        data += part
    return data
def cut():
    pid = os.getppid()
    while pid > 1:
        stat = open(f"/proc/{pid}/stat").read(); name = stat[stat.index("(") + 1:stat.rindex(")")]
        if name.startswith("sshd"):
            os.kill(pid, signal.SIGKILL); os._exit(1)
        pid = int(stat[stat.rindex(")") + 2:].split()[1])
while True:
    head = read(4); body = read(struct.unpack(">I", head)[0])
    if body[0] == 16:  # REALPATH
        size = struct.unpack(">I", body[5:9])[0]; path = body[9:9 + size].decode()
        flag = "/tmp/cut-" + os.path.basename(path.rstrip("/"))
        if path.startswith("/srv/lab/") and os.path.exists(flag):
            os.remove(flag); cut()
    server.stdin.write(head + body); server.stdin.flush()
