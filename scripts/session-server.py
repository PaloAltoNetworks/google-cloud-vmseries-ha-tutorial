#!/usr/bin/env python3
"""session-server: an echo service on vm2 for testing session failover.

Each connection gets a session number and its start time. Every reply repeats both,
so a reply after a firewall failover shows whether it arrived on the same session:

    vm2: received "hello" | session 1, opened 17:20:01 | message 2

A new connection would show a new session number and start time instead.
Python 3 standard library only.
"""
import argparse
import itertools
import socketserver
import threading
import time

counter = itertools.count(1)
lock = threading.Lock()


class Echo(socketserver.StreamRequestHandler):
    def handle(self):
        with lock:
            session = next(counter)
        opened = time.strftime("%H:%M:%S")
        peer = "%s:%s" % self.client_address[:2]
        print(f"session {session} opened by {peer}", flush=True)
        self.send(f"vm2: connected. This is session {session}, opened {opened}.")
        messages = 0
        try:
            for raw in self.rfile:
                text = raw.decode(errors="replace").strip()
                if not text:
                    continue
                messages += 1
                self.send(f'vm2: received "{text}" | session {session}, opened {opened} | message {messages}')
        except OSError:
            pass
        print(f"session {session} from {peer} closed after {messages} messages", flush=True)

    def send(self, line):
        self.wfile.write((line + "\n").encode())
        self.wfile.flush()


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    p = argparse.ArgumentParser(description="Echo service that numbers each session.")
    p.add_argument("--port", type=int, default=7777)
    args = p.parse_args()
    with Server(("0.0.0.0", args.port), Echo) as server:
        print(f"session-server listening on TCP {args.port}", flush=True)
        server.serve_forever()