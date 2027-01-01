"""The server for the checks: ChatStub.py <executable> <group>. No real account, Keychain or database."""
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
import re
from urllib.parse import parse_qs, urlsplit
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Thread
from uuid import UUID


def row(seq, state, body="message", identifier=None):
    return dict(id=identifier or str(seq), seq=seq, rev=1, author="owner" if state else "assistant",
                state=state, body=body, createdAt="2026-12-12T12:01:00Z")


def question(identifier="choice", state="pending", chosen=None, **fields):
    choices = dict(mode="single", options=[dict(id="1", label="Loft"), dict(id="2", label="Garden")], **(chosen or {}))
    return dict(id=identifier, version=1, kind="question", state=state, topicId="main", messageId="330", title="Which room?", question=choices) | fields


ANSWERED = question(state="done", result="Garden", chosen=dict(selected=["2"]))


def key(n):
    return str(UUID(int=n))


def approval(n, title, state="pending", **fields):
    return dict(dict(id=key(n), version=1, kind="approval", state=state, topicId="main", groupId="turn", symbol="mail", title=title, line="To lake.hotel@example.org",
                     account="Gmail · Studio"), **(dict(expiresAt="2035-04-01T11:00:00Z") if state == "pending" else {}), **fields)


def details(**fields):
    return dict(dict(fields=[dict(label="From", value="lea@studio.example"), dict(label="To", value="lake.hotel@example.org")], effect="Sends one message.",
                     edit=dict(label="Message", value="Is the garden room free?"),
                     exact=dict(account="google_0123456789abcdef.gmail", tool="send_message", arguments='{"to":"lake.hotel@example.org"}'),
                     approve=dict(label="Send"), decline=dict(label="Don’t send")), **fields)


# What waits in the prompt checks. The numbers are the IDs that Tests/ServerChatCheck.swift uses.
WAITING = [
    approval(101, "Send email"), approval(102, "Delete event", symbol="calendar"), approval(103, "Post comment"),
    approval(104, "Send without the request", groupId="other"), approval(105, "Too late", groupId="other") | dict(expiresAt="2020-01-01T00:00:00Z"),
    approval(107, "Add event", groupId="alone"), approval(108, "Decided on the phone", groupId="phone"),
    approval(109, "Send the invoice", groupId="invoice"),
    question(key(110), title="Which station?", question=dict(mode="text")),
    dict(id=key(111), version=2, kind="signature", state="waiting", topicId="main", title="Sign the contract"),
    approval(112, "From a newer server", groupId="other"),
    approval(115, "Send another reply", "expired", groupId="later", result="Expired at 10:31. Nothing was sent.", again=True),
    approval(113, "Send reply", "expired", groupId="late", result="Expired at 10:31. Nothing was sent.", again=True),
    dict(id=5, kind="question"), "nonsense",
]
DETAILS = {114: details(fields=[dict(label="Check first", value="You have never written to this address."), dict(label="To", value="lake.hotel@example.org")]),
           104: {k: v for k, v in details().items() if k != "exact"},
           112: details(fields=[dict(label="To", value="a@example.org", warning="New")])}


class Chat(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def page(self, messages, more=False, mode="codex", **fields):
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        fields.setdefault("capabilities",dict(contract="1.15.0",prompts=dict(question=1,approval=1,elsewhere=1)))
        fields.setdefault("replyChanges",[])
        self.wfile.write(json.dumps(dict(chatId="main", mode=mode, messages=messages, more=more, **fields)).encode())

    def refuse(self, status, reason):
        data = json.dumps(dict(error=reason)).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def tagged(self, command=None):
        """A server that leaves out a workspace the app has. It can be one from before v0.1.0-beta.15 for a while."""
        if self.path == "/v1/chat/socket":
            return self.send_error(404)
        w = self.server.tagged
        query = parse_qs(urlsplit(self.path).query)
        w["asked"].append(query.get("workspaceTag", [None])[0])
        if w["fails"] in query:
            w["fails"] = None
            return self.send_error(503)
        low, high = (int(query.get(k, [d])[0]) for k, d in (("after", 0), ("before", 10**9)))
        rows = [m for m in w["messages"] if low < m["seq"] < high]
        topics = [dict(id=t, title=t, status="", rev=1, pinned=False, archived=False) for t in w["topics"]]
        full = dict(version=w["version"], topics=topics, tasks=[])
        if command and self.path == "/v1/chat":
            assert not w["old"], "A message went to a server that is too old"
            w["sent"].append(command["body"])
            return self.page([row(50 + len(w["sent"]), "queued", command["body"], command["commandId"])])
        if command:
            w["version"] += 1
            return self.page([], workspace=dict(full, version=w["version"], topics=topics + [dict(topics[0], id="made", title="made")]))
        if w["old"]:
            # The app can read the first page. The second one lacks something it needs.
            return self.page(rows, workspace=full, capabilities=dict(contract="1.12.0", prompts={}) if w["old"] == "old" else dict(contract="1.3.0"))
        tag = "-".join(w["topics"])
        if w["asked"][-1] == tag:
            return self.page(rows, workspaceTag=tag, workspaceUpdate=dict(version=w["version"], connections=[]), prompts=dict(items=w["prompts"]))
        self.page(rows, workspaceTag=tag, workspace=full, prompts=dict(items=w["prompts"]))

    def decide(self, command):
        """Keeps what it answered, like the server, so a repeated command runs nothing twice."""
        assert set(command) == {"commandId", "decisions"} and str(UUID(command["commandId"])) == command["commandId"]
        server = self.server
        server.decisions.append(command)
        known = server.commands.get(command["commandId"])
        if known:
            assert known[0] == command["decisions"], "A command changed on retry"
            return self.outcomes(known[1])
        ids = [d["id"] for d in command["decisions"]]
        if command["decisions"] == [dict(id=key(115), action="dismiss")]:
            server.waiting = [p for p in server.waiting if not isinstance(p, dict) or p["id"] != key(115)]
            return self.answer(dict(outcomes=[dict(id=key(115), state="expired", result="Removed")]))
        if command["decisions"] == [dict(id=key(113), action="again")]:
            server.waiting = [p for p in server.waiting if not isinstance(p, dict) or p["id"] != key(113)]
            server.waiting.append(approval(114, "Send reply", groupId="late", warnings=[dict(code="new", text="You have never written to this address."), 7]))
            return self.answer(dict(outcomes=[dict(id=key(113), state="expired", next=key(114))]))
        if key(108) in ids:
            server.settle(key(108), "done", "Sent at 10:31")
            return self.refuse(409, "prompt_changed")
        if any(id not in [p["id"] for p in server.waiting if isinstance(p, dict)] for id in ids):
            return self.refuse(410, "prompt_gone")
        results = []
        for d in command["decisions"]:
            state = "unknown" if d["id"] == key(107) else {"approve": "done", "answer": "done"}.get(d["action"], "declined")
            words = dict(done="Garden" if d.get("selections") else d.get("text") or "Sent at 10:31", declined="Nothing was sent", unknown="It may be in the calendar already. Check before you ask again.")[state]
            results.append(dict(id=d["id"], state=state, result=words))
        server.commands[command["commandId"]] = command["decisions"], results
        if ids[0] in server.lose:
            server.lose.remove(ids[0])
            return  # The reply is lost. The list doesn't show it yet either.
        return self.outcomes(results)

    def outcomes(self, results):
        for r in results:
            self.server.settle(r["id"], r["state"], r["result"])
        data = json.dumps(dict(outcomes=results)).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(data)

    def answer(self, value):
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps(value).encode())

    def do_GET(self):
        if self.path.startswith("/stub/"):
            self.server.scene(self.path[6:])
            return self.outcomes([])
        if self.path == "/redirected":
            self.server.redirected = True
            return self.send_error(404)
        if self.headers["Authorization"] == "Bearer " + "b" * 64:
            self.send_response(307)
            self.send_header("Location", "/redirected")
            return self.end_headers()
        if self.headers["Authorization"] == "Bearer " + "d" * 64:
            return self.tagged()
        if self.headers["Authorization"] == "Bearer " + "e" * 64 and self.headers["X-Access-Key"] != "proxy key":
            return self.send_error(401)  # A page of a proxy, not our server's answer.
        if self.headers["Authorization"] == "Bearer " + "e" * 64:
            return self.tagged()
        if self.headers["Authorization"] != "Bearer " + "a" * 64:
            return self.refuse(401, "unauthorized")
        if self.path == "/v1/chat?limit=50&workspace=1":
            assert self.server.websocket_attempted
            self.page([row(2, "stored")], more=True)
        elif self.path == "/v1/chat?limit=50&workspace=1&after=900":
            away = self.server.away
            items = [p for p in self.server.waiting if p not in self.server.elsewhere and p not in self.server.forgotten and (not away or not isinstance(p, dict) or p["kind"] != "approval")]
            self.page([], prompts=dict(items=items, **(dict(partial=True) if away else {})), workspace=dict(version=900, topics=[], tasks=[]))
        elif self.path.startswith("/v1/chat/prompts/"):
            found = [p for p in self.server.waiting if isinstance(p, dict) and p["id"] == self.path.rsplit("/", 1)[1]]
            if not found:
                return self.refuse(410, "prompt_gone")
            n = UUID(found[0]["id"]).int
            self.page([], prompt=found[0] | (dict(details=DETAILS.get(n, details())) if found[0]["kind"] == "approval" and found[0]["state"] == "pending" else {}))
        elif self.path == "/v1/chat/browser/runs/" + str(UUID(int=40)):
            self.answer(dict(id=str(UUID(int=40)), title="Table", state="waiting", messages=[dict(author="pip", body="Inside or outside?", at="2031-05-03T09:00:01.250Z")],
                             steps=[dict(n=1, kind="click", state="done", label="19:00", site="lago.example", picture=True, at="2031-05-03T09:00:00Z")]))
        elif self.path == "/v1/chat?limit=50&workspace=1&after=330":
            self.page([], prompts=dict(items=[]), workspace=dict(version=500, topics=[], tasks=[]))
        elif self.path == "/v1/chat?limit=50&workspace=1&before=331":
            self.page([dict(row(330, None, "Which room?"), prompts=[ANSWERED])],
                      workspace=dict(version=500, topics=[], tasks=[]))
        elif self.path == "/v1/chat?limit=50&workspace=1&after=210":
            self.page([], workspace=dict(version=215, topics=[], tasks=[]),
                      replyChanges=[dict(id="failed", seq=9, rev=5, state="running")])
        elif self.path == "/v1/chat?limit=50&workspace=1&after=215":
            self.page([dict(row(218, None, "Recovered reply"), replyTo="failed")],
                      workspace=dict(version=218, topics=[], tasks=[]),
                      replyChanges=[dict(id="failed", seq=9, rev=6, state="completed")])
        elif self.path == "/v1/chat?limit=50&workspace=1&before=2":
            self.page([row(1, "stored")])
        elif self.path == "/v1/chat?limit=50&workspace=1&after=2":
            self.page([row(3, "failed")], more=True)
        elif self.path == "/v1/chat?limit=50&workspace=1&after=3":
            command = self.server.command
            reply = row(5, None, "reply")
            reply["replyTo"] = command["commandId"]
            reply["createdAt"] = "2026-12-12T12:02:00Z"
            self.page([row(4, "completed", command["body"], command["commandId"]), reply])
        elif self.path == "/v1/chat/socket":
            assert self.headers["X-Waddleby-Stream"] == "1"
            self.server.websocket_attempted = True
            self.send_error(404)
        elif self.path == "/v1/chat?limit=50&workspace=1&after=5":
            if not self.server.outage:
                self.server.outage = True
                return self.send_error(503)
            self.page([row(6, "queued")] if self.server.websocket_attempted else [])
        else:
            self.send_error(400)

    def pair(self, request):
        """Accepts exactly what the oldest supported server does. A refused request keeps the code valid."""
        assert self.headers["Authorization"] is None and request.get("name", "StudioMac") == "StudioMac"
        if request.get("code", "").startswith("PROXY") and self.headers["X-Access-Key"] != "proxy key":
            return self.send_error(401)
        contract = json.loads(Path(__file__).with_name("PairDevice.json").read_text())["request"]
        known = contract["properties"]
        if not set(contract["required"]) <= set(request) <= set(known) or any(
                not re.search(known[k].get("pattern", ""), v) or v not in known[k].get("enum", [v]) for k, v in request.items()):
            return self.send_error(400)
        self.answer(dict(token="a" * 64))

    def do_POST(self):
        assert self.headers["X-Waddleby-Contract"] == "v1"
        assert self.headers["Content-Type"] == "application/json"
        command = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path == "/v1/pair":
            return self.pair(command)
        if self.headers["Authorization"] == "Bearer " + "d" * 64:
            return self.tagged(command)
        assert self.headers["Authorization"] == "Bearer " + "a" * 64
        if self.path == "/v1/chat/prompts":
            return self.decide(command)
        if self.path.startswith("/v1/chat/browser/runs/" + str(UUID(int=40)) + "/"):
            self.server.browsed.append((self.path.rsplit("/", 1)[1], command))
            return self.answer(dict(state="sent"))
        if self.path == "/v1/chat/push":
            assert command["chatId"] == "main" and command["quiet"]
            self.server.pushed.append(command["token"])
            return self.page([], pushEnabled=True)
        if self.path == "/v1/chat/work" and command["target"] == "trip":
            self.server.saved.append((command["action"], command["rev"]))
            return self.page([], workspace=dict(version=command["rev"] + 1, topics=[], tasks=[]))
        if self.path == "/v1/chat/work":
            assert command["action"] == "retry_reply" and command["target"] == "failed" and command["rev"] == 3
            return self.page([dict(row(9, "queued", identifier="failed"), rev=4)],
                             workspace=dict(version=3, topics=[], tasks=[]))
        if self.path == "/v1/chat" and command["body"].startswith("About “"):
            assert command["body"] == "About “Watch the ferry timetable”: Only weekdays"
            self.server.told.append(command)
            if len(self.server.told) == 1:
                return  # The answer is lost after the server kept the message.
            assert command == self.server.told[0], "A retry is the same command"
            return self.page([row(400, "queued", command["body"], command["commandId"])])
        assert self.path == "/v1/chat"
        assert set(command) == {"commandId", "body"}
        assert command["commandId"] == str(UUID(command["commandId"]))
        assert self.headers["If-Match"] == '"main:codex"'
        assert command["body"] == "Hello 🐦"
        if self.server.command is None:
            self.server.command = command
            return  # Simulate lost response after committing the send.
        assert command == self.server.command
        self.page([row(4, "queued", command["body"], command["commandId"])])


with TemporaryDirectory() as work, HTTPServer(("127.0.0.1", 0), Chat) as server:
    executable, group = Path(sys.argv[1]).resolve(), sys.argv[2]
    server.elsewhere = [question("keyboard"), question()]
    server.waiting = WAITING + server.elsewhere
    server.decisions, server.commands, server.lose, server.away = [], {}, {key(103), key(109), key(110)}, False
    server.forgotten = []

    def scene(name):
        """What the server does next, for a check that asks for it."""
        prompts = {p["id"]: p for p in server.waiting if isinstance(p, dict)}
        if name.startswith("tagged-"):
            step = name[7:]
            w = server.tagged
            w["version"] += step in ("read", "new")
            w["topics"] = {"expired": ["trip"], "made": ["trip", "made"]}.get(step, w["topics"])
            w["old"] = step if step in ("old", "older") else None
            w["fails"] = {"half": "before"}.get(step)
            w["prompts"] = [approval(120, "Send email", groupId="7")] if step == "approval" else []
            code = dict(row(3, None, "A login code"), loginCode=dict(code="482913", expiresAt="2040-01-01T00:00:00Z"))
            notice = row(4, None, "Login code from shop@example.org. Never share it, even if someone asks.")
            asks = dict(row(5, None, "Which card number should I use?"), prompts=[question()])
            kept, gone = row(2, "completed", "Keep this"), row(6, "completed", "Delete this")
            w["messages"] = dict(talk=[kept, code, notice, asks, gone], erase=[kept, code], half=[kept, code, asks], new=w["messages"] + [row(w["version"], "completed", "New")],
                                 approval=[kept, row(7, "completed", "Write to the bank"), dict(row(8, None, "I drafted it. The account is 12-34."), replyTo="7")]).get(step, w["messages"])
        elif name in ("away", "back"):
            server.away = name == "away"
        elif name == "forget":
            # The deadline passes as well.
            prompts[key(109)]["expiresAt"] = "2020-01-01T00:00:00Z"
            server.forgotten.append(prompts[key(109)])
    server.scene = scene

    def settle(id, state, result):
        for p in server.waiting:
            if isinstance(p, dict) and p["id"] == id:
                p.update(state=state, result=result)
                p.pop("expiresAt", None)
    server.settle = settle
    server.tagged = dict(version=5, topics=["trip", "garden"], old=None, asked=[], sent=[], messages=[], fails=None, prompts=[])
    server.told = []
    server.browsed, server.pushed, server.saved = [], [], []
    server.websocket_attempted = False
    server.redirected = False
    server.outage = False
    server.command = None
    Thread(target=server.serve_forever, daemon=True).start()
    address = f"http://127.0.0.1:{server.server_port}"
    # The app takes an argument for a document to open. Its settings and stores stay in the temporary folder.
    subprocess.run([executable, "-ApplePersistenceIgnoreState", "YES"], cwd=work, check=True, timeout=90,
                   env=os.environ | dict(WADDLEBY_CHECK=group, WADDLEBY_STUB=address, CFFIXED_USER_HOME=work))
    # Every request to decide, in order. Closing, a second tap and whatever can't be approved are not in it.
    sent = [[(d["id"], d["action"], d.get("selections"), d.get("text")) for d in c["decisions"]] for c in server.decisions]
    if group == "windows":
        assert sent == [[("keyboard", "answer", None, "In spring")]], sent
    elif group == "app":
        assert server.saved == [("manage_project", 2), ("set_constraints", 4)], server.saved
    elif group == "server":
        assert sent == [
            [("choice", "answer", ["2"], None)],
            [(key(113), "again", None, None)],
            [(key(115), "dismiss", None, None)],
            [(key(101), "approve", None, "Is the garden room free on Friday?"), (key(102), "decline", None, None)],
            [(key(103), "approve", None, None)], [(key(103), "approve", None, None)],
            [(key(109), "approve", None, None)], [(key(109), "approve", None, None)],
            [(key(110), "answer", None, "Bern")],
            [(key(107), "approve", None, None)],
            [(key(108), "approve", None, None)],
        ], sent
        for first, second in ((4, 5), (6, 7)):
            assert server.decisions[first] == server.decisions[second], "A retry is the same command"
        assert not server.redirected, "The token followed a redirect"
        assert server.browsed == [("form", dict(form=str(UUID(int=41)), values=dict(f1="079 555 01 23")))]
        assert len(server.told) == 2 and server.pushed == ["ab" * 32, ""], (server.told, server.pushed)
        # Nothing after a command.
        assert server.tagged["asked"][:5] == [None, "trip-garden", "trip-garden", None, None], server.tagged["asked"]
        assert server.tagged["sent"] == ["Water the garden"], server.tagged["sent"]
    server.shutdown()
