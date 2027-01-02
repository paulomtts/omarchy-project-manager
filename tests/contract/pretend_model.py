"""A pretend model on this machine for the real `claude`: it asks for one tool call after
the other, whatever it was given, and keeps what came back. No account, no cost, and
nothing leaves the machine.
"""
import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class PretendModel:
    def __init__(self, calls):
        self.calls, self.offered, self.results, self.bodies = calls, [], {}, []
        model = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *_):
                pass

            def reply(self, data, kind="application/json"):
                self.send_response(200)
                self.send_header("content-type", kind)
                self.send_header("content-length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def do_GET(self):
                self.reply(b"{}")

            def do_POST(self):
                raw = self.rfile.read(int(self.headers.get("content-length") or 0))
                if "/messages" not in self.path or "count_tokens" in self.path:
                    self.reply(b'{"input_tokens": 1}')
                    return
                self.reply(model.answer(json.loads(raw)), "text/event-stream")

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.url = "http://127.0.0.1:%d" % self.server.server_port
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def close(self):
        self.server.shutdown()
        self.server.server_close()

    def answer(self, body):
        self.bodies.append(body)
        for message in body["messages"]:
            for part in message["content"] if isinstance(message["content"], list) else []:
                if part.get("type") == "tool_result":
                    self.results[part["tool_use_id"]] = (bool(part.get("is_error")), json.dumps(part.get("content")))
        step = len(self.results)
        if body.get("tools"):
            self.offered.append({t.get("name") for t in body["tools"]})
        usage = {"input_tokens": 100, "output_tokens": 1}
        if body.get("tools") and step < len(self.calls):
            name, args = self.calls[step]
            block = {"type": "tool_use", "id": "call_%d" % step, "name": name, "input": {}}
            delta, stop = {"type": "input_json_delta", "partial_json": json.dumps(args)}, "tool_use"
        else:
            block = {"type": "text", "text": ""}
            delta, stop = {"type": "text_delta", "text": "done"}, "end_turn"
        events = [
            {"type": "message_start", "message": {"id": "msg_%d" % step, "type": "message", "role": "assistant",
                                                  "model": body["model"], "content": [], "stop_reason": None,
                                                  "stop_sequence": None, "usage": usage}},
            {"type": "content_block_start", "index": 0, "content_block": block},
            {"type": "content_block_delta", "index": 0, "delta": delta},
            {"type": "content_block_stop", "index": 0},
            {"type": "message_delta", "delta": {"stop_reason": stop, "stop_sequence": None}, "usage": {"output_tokens": 20}},
            {"type": "message_stop"}]
        return "".join("event: %s\ndata: %s\n\n" % (e["type"], json.dumps(e)) for e in events).encode()
