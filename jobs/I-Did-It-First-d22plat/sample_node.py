"""Serves the made-up network of the repository's own test_cli.py on 127.0.0.1. Usage: python3 sample_node.py PORT LOG"""
import importlib.util, json, socketserver, sys
from http.server import ThreadingHTTPServer
from pathlib import Path
port, log = int(sys.argv[1]), sys.argv[2]
spec = importlib.util.spec_from_file_location("cli_tests", Path(__file__).resolve().parent / "repo/SRC/TEST/test_cli.py")
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
plain = m.answer
def answer(mode, method, params):
    r = plain(mode, method, params)
    with open(log, "a") as f: f.write(json.dumps([mode, method, params, r]) + "\n")
    return r
m.answer = answer
class S(ThreadingHTTPServer):
    daemon_threads = True
    connections = 0
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = "127.0.0.1", self.server_address[1]
print("listening on", port, flush=True)
S(("127.0.0.1", port), m.Node).serve_forever()
