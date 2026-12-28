#!/usr/bin/env python3
# Answers Quickshell's Hyprland IPC requests from a JSON file, so the window
# list can change and answer slowly without a real compositor.
import json
import os
import socket
import sys
import threading
import time

base = sys.argv[1]
responses_path = sys.argv[2]
request_path = os.path.join(base, ".socket.sock")
event_path = os.path.join(base, ".socket2.sock")
log_path = os.path.join(base, "requests.log")

os.makedirs(base, exist_ok=True)
for path in (request_path, event_path):
    try:
        os.unlink(path)
    except FileNotFoundError:
        pass

last = {}


def load():
    global last
    try:
        with open(responses_path) as handle:
            value = json.load(handle)
        if isinstance(value, dict):
            last = value
    except Exception:
        pass
    return last


def log(line):
    with open(log_path, "a") as handle:
        handle.write(line + "\n")


def empty_for(key):
    if key in ("clients", "monitors", "workspaces", "layers", "workspacerules"):
        return []
    return {}


def handle_request(conn):
    try:
        data = conn.recv(65536).decode()
    except Exception:
        conn.close()
        return
    for command in data.splitlines():
        command = command.strip()
        if not command:
            continue
        log("REQ " + command)
        if not command.startswith("j/"):
            continue
        key = command[2:]
        responses = load()
        payload = responses.get(key, empty_for(key))
        delays = responses.get("_delay", {})
        delay = delays.get(key, 0) if isinstance(delays, dict) else 0
        if delay:
            time.sleep(float(delay))
        try:
            conn.sendall(json.dumps(payload).encode())
        except Exception:
            pass
    conn.close()


def request_server(sock):
    while True:
        conn, _ = sock.accept()
        threading.Thread(target=handle_request, args=(conn,), daemon=True).start()


def event_server(sock):
    while True:
        conn, _ = sock.accept()

        def drain(c):
            try:
                while c.recv(4096):
                    pass
            except Exception:
                pass

        threading.Thread(target=drain, args=(conn,), daemon=True).start()


requests = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
requests.bind(request_path)
requests.listen(16)
events = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
events.bind(event_path)
events.listen(16)
threading.Thread(target=request_server, args=(requests,), daemon=True).start()
threading.Thread(target=event_server, args=(events,), daemon=True).start()
while True:
    time.sleep(3600)
