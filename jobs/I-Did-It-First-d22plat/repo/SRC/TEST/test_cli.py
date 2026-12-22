"""Offline CLI regression tests. Run python3 SRC/TEST/test_cli.py after building.

The fixture is a blank, ASCII PDF and two signed type-2 transactions for a
fictional chain. The second pays a higher fee for the same nonce and payload.
No keys, live node or signing library are needed. Real curl talks to loopback.
"""
import argparse
import hashlib
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
from pathlib import Path
import re
import subprocess
import tempfile
import threading
import unittest


HERE = Path(__file__).resolve().parent
BINARY = HERE.parent / "LEAN/.lake/build/bin/baif-verify-lean"
FIXTURE = json.loads((HERE / "fixture.json").read_text())
PDF = FIXTURE["pdf"].encode("ascii")
FINAL = FIXTURE["evidence"]
EARLY = dict(FINAL, packageKind="evidence_before_finality", finality=None)
BACKUP = dict(EARLY, packageKind="pending_record_backup")
REPLACEMENT = FIXTURE["replacement"]
TX = FINAL["transaction"]
DATE = FINAL["inclusion"]["blockTime"]
BLOCK = FINAL["inclusion"]["blockHash"]
DIGEST = hashlib.sha256(PDF).hexdigest()
MISSING = object()


def answer(mode, method, params):
    """Serve the recorded transaction or a selected variation of its history."""
    if mode == "replacement_no_receipt":
        if method == "eth_getTransactionReceipt":
            return None
        mode = "replacement"
    tx_hash = REPLACEMENT["hash"] if mode == "replacement" else TX["hash"]
    if method == "eth_chainId":
        return hex(int(FINAL["network"]["chainId"]))
    if method == "eth_getTransactionCount":
        return "0x1"
    if method == "eth_getTransactionReceipt":
        if mode == "no_receipt" or params != [tx_hash]:
            return None
        if mode == "wrong_receipt":
            tx_hash = "0x" + "ab" * 32
        return dict(transactionHash=tx_hash, blockNumber="0xa", blockHash=BLOCK,
                    status="0x1", transactionIndex="0x0", gasUsed=hex(24240),
                    effectiveGasPrice="0x3" if mode == "replacement" else "0x2")
    if method == "eth_getBlockByNumber":
        tag, full = params
        if tag == "finalized":
            n = 9 if mode == "pending" else 20
        else:
            n = int(tag, 16)
        block = dict(number=hex(n), hash=f"0x{n:064x}", baseFeePerGas="0x1",
                     timestamp=hex(1704067200 + 12 * (n - 10)), transactions=[])
        if n == 20:
            block["hash"] = FINAL["finality"]["finalizedBlockHash"]
        if n == 10:
            if mode == "no_block":
                return None
            if mode != "no_receipt":
                block.update(hash=BLOCK, transactions=[REPLACEMENT if full else tx_hash])
        return block
    raise ValueError(method)


class Node(BaseHTTPRequestHandler):
    def setup(self):
        # Count connections even if the request is malformed or incomplete.
        self.server.connections += 1
        super().setup()

    def do_POST(self):
        req = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        reply = dict(jsonrpc="2.0", id=req["id"])
        mode = self.path[1:]
        if mode == "error":
            reply["error"] = dict(code=-32603, message="Synthetic node error")
        else:
            reply["result"] = answer(mode, req["method"], req["params"])
        data = json.dumps(reply).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


class Checker(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not BINARY.is_file():
            raise FileNotFoundError(f"Build {BINARY} first or pass --binary PATH")
        cls.node = HTTPServer(("127.0.0.1", 0), Node)
        cls.addClassCleanup(cls.node.server_close)
        thread = threading.Thread(target=cls.node.serve_forever, args=(0.05,), daemon=True)
        thread.start()
        cls.addClassCleanup(thread.join)
        cls.addClassCleanup(cls.node.shutdown)

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        (self.folder / "sample.pdf").write_bytes(PDF)

    def invoke(self, *args, evidence=FINAL, mode="normal"):
        path = self.folder / "missing.json"
        if evidence is not MISSING:
            path = self.folder / "evidence.json"
            path.write_text(json.dumps(evidence))
        url = f"http://127.0.0.1:{self.node.server_port}/{mode}"
        self.node.connections = 0
        p = subprocess.run([BINARY, path.name, "--rpc", url, *args], cwd=self.folder,
                           capture_output=True, text=True, timeout=15)
        self.assertNotIn("python", p.stderr.lower())
        return p

    def report(self, code, outcome, *args, **kwargs):
        p = self.invoke(*args, **kwargs)
        self.assertEqual(p.returncode, code, p.stderr)
        doc = json.loads(p.stdout)
        self.assertEqual(doc["outcome"], outcome)
        chain = doc["result"]["chain"]
        if code == 0:
            self.assertEqual(chain["recordedTime"], DATE)
            self.assertEqual(chain["status"], "valid")
            self.assertEqual(chain["finality"], "finalized")
            self.assertEqual(chain["chainId"], FINAL["network"]["chainId"])
            self.assertEqual(chain["blockHash"], BLOCK)
        elif outcome in ("pending", "match_pending", "unavailable"):
            self.assertIsNone(chain["recordedTime"])
        return chain

    def rejected(self, code, diagnostic, *args, **kwargs):
        p = self.invoke(*args, **kwargs)
        self.assertEqual(self.node.connections, 0)
        self.assertEqual(p.returncode, code, p.stderr)
        self.assertEqual(p.stdout, "")
        self.assertIn(diagnostic.lower(), p.stderr.lower())
        return p.stderr

    def test_comparisons(self):
        self.assertEqual(DIGEST, FINAL["documentSha256"])
        chain = self.report(0, "pdf_confirmed", "--pdf", "sample.pdf")
        self.assertEqual(chain["transactionHash"], TX["hash"])
        self.report(0, "confirmed_no_file")
        self.report(0, "digest_confirmed", "--sha256=" + DIGEST)
        self.report(0, "digest_confirmed", "--sha256", DIGEST.upper())
        self.report(0, "digest_confirmed", "--sha256", f" {DIGEST[:2]} {DIGEST[2:]} ")
        self.report(0, "digest_confirmed", "--sha256=bad", "--sha256", DIGEST)
        self.report(1, "mismatch", "--sha256", "00" * 32)
        (self.folder / "sample.pdf").write_bytes(PDF + b"\n")
        self.report(1, "mismatch", "--pdf", "sample.pdf", mode="error")
        self.assertGreater(self.node.connections, 0)

    def test_altered_evidence(self):
        wrong_hash = dict(TX, hash="0x" + "00" * 32)
        wrong_date = dict(FINAL["inclusion"], blockTime=FINAL["generatedAt"])
        for field, value, reason in (("transaction", wrong_hash, "signature"),
                                     ("inclusion", wrong_date, "block_time")):
            with self.subTest(field=field):
                chain = self.report(1, "invalid", evidence={**FINAL, field: value})
                self.assertEqual(chain["reason"], reason)
                self.assertIsNone(chain["recordedTime"])

    def test_options(self):
        for option in ("--pdf", "--sha256"):
            for args in ([option, ""], [option + "="], [option + "=", option, DIGEST]):
                with self.subTest(args=args):
                    self.rejected(2, option, *args)
        for value in ("aa", " ", "0" * 66, "0" * 63, "g" * 64):
            with self.subTest(value=value):
                message = self.rejected(2, "--sha256", "--sha256=" + value)
                self.assertIn("usage:", message.lower())
        self.rejected(2, "--sha256", "--sha256", DIGEST, "--sha256=00", "--signers", "missing.json")
        self.rejected(1, "evidence_file", "--sha256=bad", evidence=MISSING)

    def test_local_errors(self):
        self.rejected(1, "Expected an evidence object at the top level.", evidence=None)
        self.rejected(1, "packageKind", evidence=dict(FINAL, finality=None))
        self.rejected(1, "package_kind", evidence=dict(FINAL, package_kind="evidence"))
        self.rejected(2, "--signers", "--signers=")
        (self.folder / "null.json").write_text("null")
        self.rejected(2, "--signers", "--signers", "null.json")

    def test_missing_files(self):
        for label, code, args in (("evidence", "evidence_file", []),
                                  ("pdf", "pdf_file", ["--pdf", "missing.pdf"]),
                                  ("signer", "signers_file", ["--signers", "missing.json"])):
            with self.subTest(code=code):
                message = self.rejected(1, code, *args, evidence=FINAL if args else MISSING)
                self.assertIn(label, message.lower().replace(code, ""))

    def test_signers(self):
        for start, code, outcome in ((DATE, 0, "pdf_confirmed"),
                                     (FINAL["generatedAt"], 1, "invalid")):
            with self.subTest(start=start):
                history = dict(network=FINAL["network"],
                               signers=[dict(address=TX["sender"], activeFrom=start)])
                (self.folder / "signers.json").write_text(json.dumps(history))
                chain = self.report(code, outcome, "--signers", "signers.json", "--pdf", "sample.pdf")
                if code == 1:
                    self.assertEqual(chain["reason"], "sender_not_in_signer_history")

    def test_pending_and_backup(self):
        self.report(2, "pending", evidence=EARLY, mode="pending")
        self.report(2, "match_pending", "--pdf", "sample.pdf", evidence=EARLY, mode="pending")
        self.report(2, "processing", evidence=dict(BACKUP, transaction=None, inclusion=None))
        self.report(2, "completing", evidence=BACKUP)

    def test_mixed_aliases(self):
        inclusion = dict(EARLY["inclusion"])
        inclusion["block_number"] = inclusion.pop("blockNumber")
        mixed = dict(EARLY, inclusion=inclusion)
        self.report(0, "confirmed_no_file", evidence=mixed)
        self.report(1, "mismatch", "--sha256", "00" * 32, evidence=mixed)
        self.report(2, "pending", evidence=mixed, mode="pending")
        mixed["package_kind"] = mixed.pop("packageKind")
        self.report(0, "confirmed_no_file", evidence=mixed)
        pending = self.invoke(evidence=mixed, mode="pending")
        self.assertEqual(pending.returncode, 2)
        self.assertEqual(json.loads(pending.stdout)["outcome"], "pending")
        self.assertIn("provisional", pending.stderr)

    def test_provider_failure(self):
        for mode in ("error", "no_receipt", "no_block", "wrong_receipt"):
            with self.subTest(mode=mode):
                chain = self.report(2, "unavailable", mode=mode)
                expected = "pruned" if mode == "no_receipt" else "provider_unreachable"
                self.assertEqual(chain["reason"], expected)

    def test_version(self):
        source = (HERE.parent / "LEAN/CODE/Shell/Native.lean").read_text()
        version = re.search(r'^def version : String := "([^"]+)"$', source, re.M).group(1)
        lean = (HERE.parent / "LEAN/lean-toolchain").read_text().strip().rsplit(":v", 1)[1]
        for option in ("--version", "-V"):
            with self.subTest(option=option):
                p = subprocess.run([BINARY, option], cwd=self.folder,
                                   capture_output=True, text=True, timeout=15)
                self.assertEqual(p.returncode, 0, p.stderr)
                self.assertEqual(p.stdout, f"baif-verify-lean {version} (Lean {lean})\n")
                self.assertEqual(p.stderr, "")
        self.rejected(2, "unrecognized arguments: --version", "--version")

    def test_replacement(self):
        prior = dict(EARLY, inclusion=dict(EARLY["inclusion"], blockNumber="9",
                                          blockHash=f"0x{9:064x}", blockTime="2023-12-31T23:59:48Z"))
        args = ["--pdf", "sample.pdf", "--search-back", "0", "--search-ahead"]
        self.report(2, "unavailable", *args, "0", evidence=prior, mode="replacement")
        chain = self.report(0, "pdf_confirmed", *args, "1", evidence=prior, mode="replacement")
        self.assertEqual(chain["transactionHash"], REPLACEMENT["hash"])
        self.assertEqual(chain["blockNumber"], "10")
        chain = self.report(2, "unavailable", *args, "1", evidence=prior, mode="replacement_no_receipt")
        self.assertEqual(chain["reason"], "pruned")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, default=BINARY)
    BINARY = parser.parse_args().binary.resolve()
    unittest.main(argv=[__file__], verbosity=2)
