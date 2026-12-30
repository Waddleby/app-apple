"""Serve a fictional workspace on loopback, for looking at the apps without a real server.

Run `python3 Tests/ReviewServer.py`, then paste the printed setup code into Pair device in a simulator.
Nothing is stored. Restarting resets every answer and message.
"""
from base64 import b64decode, b64encode
from datetime import datetime, timedelta, timezone
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import struct
import sys
import zlib
from threading import Lock
from time import sleep
from urllib.parse import parse_qs, urlsplit
from uuid import UUID, uuid5

TOKEN = "a" * 64
NOW = datetime.now(timezone.utc).replace(microsecond=0)
lock = Lock()


def uid(name):
    return str(uuid5(UUID(int=0), name))


def stamp(**ago):
    return (NOW - timedelta(**ago)).isoformat().replace("+00:00", "Z")


def later(**ahead):
    return (NOW + timedelta(**ahead)).isoformat().replace("+00:00", "Z")


JAPAN, KILN, HOME, TAX, WEEKEND = (uid(name) for name in ("japan", "kiln", "home", "tax", "weekend"))
clock = 0
messages = []
snoozes = []


def say(author, body, ago, topic=None, name=None, **fields):
    global clock
    clock += 1
    row = dict(id=uid(name or f"message-{clock}"), seq=clock, rev=fields.pop("rev", 1), author=author, body=body, createdAt=stamp(minutes=ago), **fields)
    if topic:
        row["topicId"] = topic
    if author == "owner":
        row.setdefault("state", "completed")
    messages.append(row)
    return row


say("assistant", "Good morning. Lake Hotel promised a confirmation by Friday at noon. The kiln delivery moved to Friday. Your dentist appointment is at 16:30.", 95)
say("owner", "Can you ask the studio to hold the big kiln for Saturday?", 54)
say("assistant", "I drafted it. Have a look before it goes out.", 53, name="email-message", replyTo=messages[-1]["id"])
say("owner", "Also, is it going to rain on the way to the dentist?", 45)
say("assistant", "Dry until about 18:00. You won’t need the umbrella.", 45)
HOURS = [(NOW.replace(minute=0, second=0) + timedelta(hours=n)).isoformat() for n in range(24)]
SKIES = ["cloudy", "rain", "rain", "drizzle", "partly_cloudy", "clear"]
say("assistant", "Login code from no-reply@example.org. Never share it, even if someone asks.", 42, loginCode=dict(code="482913", expiresAt=later(minutes=10)))
say("owner", "What’s the weather in Lucerne?", 40)
say("assistant", "Take an umbrella until about two.", 39, name="forecast", widget=dict(
    key="weather/Lucerne", symbol="weather", title="Weather in Lucerne", summary="8° in Lucerne", blocks=[dict(type="forecast",
        place="Lucerne", latitude=47.05, longitude=8.31, zone="Europe/Zurich", provider="apple",
        now=dict(at=stamp(), celsius=7.6, sky="cloudy", rainPercent=20, windKmh=18),
        hours=[dict(at=at, celsius=7 + n % 5, sky=SKIES[n % 6], rainPercent=[20, 80, 70, 30, 0, 0][n % 6], windKmh=18, night=n > 8) for n, at in enumerate(HOURS)],
        days=[dict(date=(NOW + timedelta(days=n)).date().isoformat(), sky=sky, low=low, high=high, rainPercent=rain)
              for n, (sky, low, high, rain) in enumerate([("rain", 4, 12, 80), ("rain", 6, 11, 90), ("partly_cloudy", 5, 15, 10), ("clear", 7, 19, 0), ("thunderstorm", 9, 18, 60), ("clear", 6, 17, 0), ("snow", -1, 5, 70)])],
        alerts=[dict(title="Strong wind", until=later(hours=5), link="https://weatherkit.apple.com/alertDetails/example")])]))
say("owner", "How do I walk to the Lion Monument from the station?", 38)
STATION, LION = dict(name="Lucerne station", latitude=47.0502, longitude=8.3102), dict(name="Lion Monument", latitude=47.0584, longitude=8.3106)
say("assistant", "About 20 minutes, mostly along the lake.", 37, name="walk", widget=dict(
    key="maps/walk", symbol="route", title="Lucerne station to Lion Monument", detail="1.6 km on foot", summary="21 min on foot to Lion Monument", lead=dict(kind="duration", seconds=1240),
    blocks=[dict(type="map", route=dict({"from": STATION}, to=LION, mode="walking", provider="apple", meters=1640, seconds=1240,
        path=[[47.0502, 8.3102], [47.0517, 8.3093], [47.0529, 8.3098], [47.0541, 8.3119], [47.0556, 8.3125], [47.0572, 8.3113], [47.0584, 8.3106]]))],
    links=[dict({"from": STATION}, kind="maps", label="Open in Maps", to=LION, mode="walking")], source=dict(name="Apple Maps")))


def thread(name, title, state, **fields):
    return dict(account="t3code_0123456789abcdef", environment=uid("studio-mac"), id=uid(name), title=title,
                project="studio-site", model="Claude Opus 5.6", state=state, **fields)


def coding_card(t):
    text, tone, verb = {"working": ("Working", "info", "Open"), "question": ("Needs your answer", "attention", "Answer"), "approval": ("Needs your approval", "attention", "Approve"),
                        "finished": ("Finished", "good", "Open")}.get(t["state"], ("Stopped", None, "Open"))
    status = dict(text=text, tone=tone) | {k: t[k] for k in ("since", "until") if t.get(k)}
    pull = t.get("pullRequest")
    return dict(key=t["account"] + "/" + t["id"], symbol="terminal", title=t["title"], detail=t["project"] + " · " + t["model"], summary=t["title"] + ": " + text, status=status,
                blocks=[dict(type="text", text=t["said"])] if t.get("said") else [],
                links=[dict(kind="t3code", label=verb, environment=t["environment"], thread=t["id"])] + ([dict(kind="web", label=f"PR #{pull['number']} · Open", url=pull["url"], own=True)] if pull else []))


# Only the first card keeps an old state. The workspace carries the current one.
coding = [thread("booking-form", "Rebuild the booking form", "finished", since=stamp(minutes=49), until=stamp(minutes=12),
                 said="The form now checks dates before it sends. All tests pass.",
                 pullRequest=dict(number=148, state="open", url="https://github.com/example/studio-site/pull/148")),
          thread("old-prices", "Import the old price list", "question", since=stamp(minutes=31)),
          thread("photo-sizes", "Shrink the gallery photos", "approval", since=stamp(minutes=22))]
say("owner", "How is the booking form going?", 36)
say("assistant", "It’s still running. Nothing needs you yet.", 36,
    widget=coding_card(coding[0] | dict(state="working", said=None, until=None, pullRequest=None)))
say("assistant", "“Import the old price list” in studio-site has a question for you.", 30, name="prices-message")
say("assistant", "“Shrink the gallery photos” in studio-site needs your permission to continue.", 21, name="photos-message")
say("owner", "Four of us, 10 nights, about €6,000 without flights. Somewhere quiet in Kyoto.", 1500, JAPAN)
say("assistant", "Got it. I’ll keep the total under €6,000 and look for quiet streets within walking distance of a station.", 1499, JAPAN)
say("assistant", "I found three places to stay in Kyoto that fit.", 65, JAPAN, name="shortlist-message")
say("owner", "Maple Court looks right. What about Tokyo?", 61, JAPAN)
say("assistant", "I’m comparing hotels near Ueno and Yanaka now.", 60, JAPAN, name="research-message",
    scheduleLinks=[dict(id=uid("research"), topicId=JAPAN, kind="research", cadence="once", outcome="running",
                        detail="Compare hotels for four near Ueno and Yanaka", when=stamp(minutes=60), delivery=False)])
say("assistant", "Which area should we stay in?", 40, JAPAN, name="area-message")
say("assistant", "Delivery moved to Friday. The studio needs the new date.", 83, KILN, name="kiln-message",
    documents=[dict(id=uid("plan"), topicId=KILN, title="Delivery plan", body=None)])
say("assistant", "The study window has been open for 10 minutes and nobody’s home.", 1600, HOME)
say("owner", "That’s fine, leave it.", 1590, HOME)
say("assistant", "I found 11 of the 12 receipts. The March train ticket is missing.", 2900, TAX, name="receipts-message")

pictures = {}
# What the owner sends. Parts wait here until their message arrives.
uploads, previews = {}, {}


def train(start, minutes, line, platform, **fields):
    return dict(departure=later(minutes=start), arrival=later(minutes=start + minutes), line=line, platform=platform, **(dict(transfers=0) | fields))


def drawn(name, width, height, color):
    """A picture without a file: a round shape on a sky that fades."""
    def pixel(x, y):
        inside = (x - width / 2) ** 2 + (y - height * 0.6) ** 2 < (height * 0.28) ** 2
        return bytes(color if inside else (90 + 120 * y // height, 150 + 60 * y // height, 225))
    rows = b"".join(b"\0" + b"".join(pixel(x, y) for x in range(width)) for y in range(height))
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")
    pictures[uid(name)] = data
    return dict(id=uid(name), topicId=WEEKEND, name=name + ".png", kind="image", size=len(data), thumbnailSize=len(data), digest=sha256(data).hexdigest(), rev=1)


# One answer for every kind of card.
say("owner", "When’s the next train to Bern?", 30, WEEKEND)
say("assistant", "The next one leaves in a few minutes with one change, but it’s running a little late.", 30, WEEKEND, name="trains", widget=dict(
    key="sbb/trips", symbol="train", title="Lucerne to Bern", summary="Lucerne to Bern", blocks=[dict(type="trips",
        **{"from": "Lucerne"}, to="Bern", zone="Europe/Zurich", provider="transport.opendata.ch", trips=[
            train(-24, 66, "IR 15", "5"), train(9, 66, "IC 21 → IC 8", "7", transfers=1, delayMinutes=4, expected=later(minutes=79)),
            train(36, 66, "IR 15", "5", cancelled=True), train(63, 60, "IC 61", "3")])]))
say("owner", "Where could we swim?", 28, WEEKEND)
SPOTS = [("Lido", "Lidostrasse 6a, Lucerne", 47.0525, 8.3372), ("Ufschötti", "Alpenquai, Lucerne", 47.0421, 8.3186), ("Seebad", "Nationalquai, Lucerne", 47.0545, 8.3163)]
spots = [dict(name=name, latitude=lat, longitude=lon) for name, _, lat, lon in SPOTS]
say("assistant", "Three are close by. Ufschötti is free.", 28, WEEKEND, name="places", widget=dict(key="maps/swim", symbol="map", title="Swimming spots", summary="Swimming spots", blocks=[
    dict(type="map", places=spots), dict(type="list", style="numbered", items=[dict(title=p["name"], detail=s[1], link=dict(kind="maps", to=p)) for p, s in zip(spots, SPOTS)])]))


def web(url, own=True):
    return dict(kind="web", url=url, own=own)


def event(title, detail, start, length, **fields):
    return dict(title=title, detail=detail, start=later(minutes=start), end=later(minutes=start + length), **fields)


OVERLAPS = dict(text="Overlaps", tone="warning")
say("owner", "What’s on today?", 20, WEEKEND)
say("assistant", "Two things overlap this afternoon.", 20, WEEKEND, name="agenda", widget=dict(
    key="calendar/today", symbol="calendar", title="Today", detail="Studio", summary="4 events. Next: Site visit", zone="Europe/Zurich", blocks=[dict(type="list", style="agenda", items=[
        event("Planning", "Studio 2", -90, 45, link=web("https://calendar.google.com/a")), event("Call with Lake Hotel", "Google Meet", -10, 30, link=web("https://calendar.google.com/b")),
        event("Site visit", "Pier 1, Lucerne", 150, 90, badge=OVERLAPS), event("Paint samples for the workshop and the new reception", "Studio Nord", 210, 30, badge=OVERLAPS)])],
    source=dict(name="Google Calendar", account="Studio", checkedAt=stamp(minutes=20))))
say("owner", "And my tasks?", 18, WEEKEND)
say("assistant", "The quote is late.", 18, WEEKEND, name="todo", widget=dict(
    key="tasks/tasks", symbol="tasks", title="Tasks", detail="9 open", summary="9 open tasks, 1 overdue", blocks=[dict(type="list", omitted=2, items=[
        dict(title="Send the revised quote", detail="Studio orders", value=dict(kind="date", date=(NOW - timedelta(days=1)).date().isoformat()), badge=dict(text="Overdue", tone="warning")),
        dict(title="Buy tram tickets", detail="Lucerne day trip", value=dict(kind="date", date=NOW.date().isoformat())),
        dict(title="Order hellebores", detail="Winter garden", value=dict(kind="date", date=(NOW + timedelta(days=3)).date().isoformat()))] + [dict(title=t) for t in ("Renew the library card", "Call the framer", "Water the ferns", "Return the drill")])],
    links=[dict(kind="web", label="Open Tasks", url="https://tasks.google.com/", own=True)], source=dict(name="Google Tasks", account="Personal", checkedAt=stamp(minutes=18))))
say("owner", "How warm is it in the studio?", 15, WEEKEND)
say("assistant", "It’s warming up again.", 15, WEEKEND, name="climate", widget=dict(
    key="home/temperature", symbol="thermometer", title="Studio temperature", detail="Last 24 hours", summary="21.4 °C now", zone="Europe/Zurich", lead=dict(kind="number", number=21.4, unit="°C", digits=1), blocks=[
        dict(type="chart", style="line", unit="°C", digits=1, points=[dict(at=stamp(minutes=120 * (12 - n)), **({} if v is None else dict(value=v))) for n, v in enumerate([21.2, 22.4, 23.1, 22.6, 21.4, 20.2, None, None, 17.9, 17.6, 18.8, 20.6, 21.4])])],
    source=dict(name="Home Assistant", checkedAt=stamp(minutes=15))))
say("owner", "Is the terrace door closed?", 12, WEEKEND)
say("assistant", "No, it’s open.", 12, WEEKEND, name="door", widget=dict(
    key="home/door", symbol="door", title="Terrace door", detail="Opened 2 times today", summary="Open for 25 minutes", zone="Europe/Zurich", status=dict(text="Open", tone="warning", since=stamp(minutes=25)), blocks=[
        dict(type="chart", style="spans", **{"from": stamp(minutes=300)}, to=stamp(), rest="Closed", spans=[
            {"from": stamp(minutes=230), "to": stamp(minutes=205), "label": "Open", "tone": "warning"}, {"from": stamp(minutes=25), "to": stamp(), "label": "Open", "tone": "warning"}])],
    source=dict(name="Home Assistant", checkedAt=stamp(minutes=12))))
say("owner", "Show me the pictures I sent.", 10, WEEKEND)
say("assistant", "These are the two you sent.", 9, WEEKEND, name="saved", widget=dict(
    key="pictures:Weekend in Lucerne", symbol="image", title="Images from Weekend in Lucerne", summary="2 images from Weekend in Lucerne", blocks=[dict(type="pictures", items=[
        dict(file=drawn("sunset", 360, 240, (250, 190, 70)), caption="Sent 2 May 2031, 18:30"), dict(file=drawn("poster", 200, 360, (190, 60, 50)), caption="Sent 1 May 2031, 09:12")])]))
say("owner", "What will the trip cost?", 8, WEEKEND)
say("assistant", "About CHF 100 for each of you.", 8, WEEKEND, name="budget", widget=dict(
    key="pip/budget", symbol="chart", title="Lucerne day trip", summary="Lucerne day trip, CHF 612.50", lead=dict(kind="money", amount="612.50", currency="CHF"), blocks=[
        dict(type="chart", style="bars", bars=[dict(label=label, value=dict(kind="money", amount=amount, currency="CHF")) for label, amount in (("Lunch", "312.50"), ("Ferry", "204"), ("Tram", "54"), ("Coffee", "42"))])]))
say("owner", "How is the air?", 5, WEEKEND)
say("assistant", "It’s good.", 5, WEEKEND, name="newer", widget=dict(
    key="air/air", symbol="air", title="Air quality", summary="The index is 31, which is good for being outside.", status=dict(text="Good", tone="good"), blocks=[dict(type="gauge", value=31)],
    links=[dict(kind="web", label="Open the station", url="https://air.example/")]))

say("owner", "Ask Lake Hotel about the garden room, and take the paint samples off my calendar.", 4, WEEKEND, name="ask-hotel")
say("assistant", "Both are ready for you.", 4, WEEKEND, name="hotel-message", replyTo=uid("ask-hotel"))
say("assistant", "Which rooms work for you?", 3, WEEKEND, name="rooms-message")
say("owner", "What came of my other requests?", 2, WEEKEND, name="ask-outcomes")
say("assistant", "Here is where they stand.", 2, WEEKEND, name="outcomes-message", replyTo=uid("ask-outcomes"))
say("owner", "Can you book Lago for two at seven?", 5, WEEKEND)
say("assistant", "The table is free. Have a look before I reserve it.", 5, WEEKEND, name="browser", jobs=[
    dict(id=uid("browser-work"), title="Reserve a table at Trattoria Lago", state="working", step="Starting", updated=stamp(minutes=5)),
    dict(id=uid("browser-orto"), title="Table at Orto", state="working", step="Starting", updated=stamp(minutes=5))])
# The card of a finished job is one small line. Its result is a message that opens the session. An earlier one only has a summary.
boat = dict(id=uid("browser-boat"), title="Boat times on Saturday", state="done", step="Done", link="https://boats.example/times", shot=2, updated=stamp(minutes=4))
hotel = dict(id=uid("browser-hotel"), title="Rooms by the lake", state="stopped", step="Stopped", link="https://rooms.example/", shot=2, updated=stamp(minutes=4))
trains = dict(id=uid("browser-trains"), title="Trains to Vitznau", state="done", step="Done", link="https://trains.example/", shot=1, updated=stamp(minutes=3))
departures = """The 8:06 gets you to the first boat. It costs CHF 26.

| Train | CHF | Leaves | Arrives | Changes | Platform | Seat reservation |
| --- | ---: | --- | --- | --- | --- | --- |
| [InterRegio 8:06](https://trains.example/806) | 26 | 8:06 | 9:01 | none | 7 | not needed |
| [Regional 8:10](https://rail.example/810) | 19 | 8:10 | 9:25 | Olten | 3 | not possible |
| [InterRegio 9:06](https://trains.example/906) | 26 | 9:06 | 10:01 | none | 7 | not needed |

The 8:10 is cheaper but misses the boat."""
say("owner", "When does the first boat leave on Saturday? And look for a room by the lake.", 4, WEEKEND)
say("assistant", "I’ll check both.", 4, WEEKEND, jobs=[dict(boat, state="working"), trains, dict(hotel, state="working")])
say("assistant", "The first boat from Lucerne leaves at 9:12 on Saturday and reaches Vitznau at 10:09.", 3, WEEKEND, browsed=dict(boat, seconds=250))
say("assistant", departures, 3, WEEKEND, session=dict(trains, seconds=130, sites=["trains.example", "rail.example"]))
say("assistant", "Take the steamboat back. It is slower, but it is the only one with a restaurant.\n\nThe last one leaves Vitznau at 17:42. The fast boats run until 19:10.\n\nhttps://boats.example/steam\nhttps://lake.example/return", 2, WEEKEND, scheduleLinks=[
    dict(id=uid("boat-research"), topicId=WEEKEND, kind="research", cadence="once", detail="Best way back from Vitznau", outcome="delivered", when=stamp(minutes=2), delivery=True, searchQueries=["steamboat Vitznau Lucerne"], visitedSites=["boats.example", "lake.example"])])
drawn("page", 390, 844, (235, 225, 210))

# Jobs in the shared browser. Their messages stay out of the conversation.
jobs = [
    dict(id=uid("browser-work"), title="Reserve a table at Trattoria Lago", state="waiting", step="Needs your details for lago.example", link="https://lago.example/reserve", tint="#1d5262", decided="You chose Friday, 19:00", shot=3, updated=stamp(minutes=2),
         said="Trattoria Lago has a table for two on Friday at 19:00, inside. The terrace is closed.", form=dict(
            id=uid("browser-form"), site="lago.example", secure=True, button="Reserve now", signIn=False,
            summary=["Table for 2 on Friday 9 May at 19:00. Free of charge."], details=[dict(label="Date", value="Friday 9 May"), dict(label="Guests", value="2"), dict(label="Time", value="19:00")],
            fields=[dict(id="f1", label="First and last name", kind="text", required=True, autocomplete="name"), dict(id="f2", label="Phone", kind="tel", required=True, autocomplete="tel"),
                    dict(id="f3", label="Occasion", kind="choice", required=False, options=["Birthday", "Anniversary"]), dict(id="f4", label="I accept the house rules", kind="check", required=True)])),
    dict(id=uid("browser-orto"), title="Table at Orto", state="waiting", step="Lunch or dinner?", link="https://orto.example/", tint="#6b5114", shot=2, updated=stamp(minutes=1),
         said="Orto is full on Friday evening.\n\nLunch or dinner on Saturday?", question=dict(id=uid("browser-question"), text="Lunch or dinner on Saturday?", choices=["Lunch", "Dinner"])),
    dict(boat, said="The first boat from Lucerne leaves at 9:12 on Saturday and reaches Vitznau at 10:09.\n\n| Boat | Arrives | Price |\n|---|---|---:|\n| 9:12 | 10:09 | CHF 28 |\n| 10:12 | 11:20 | CHF 28 |"), dict(hotel, said="I stopped before I found a room."), dict(trains, said=departures)]
threads = {job["id"]: dict(steps=[
    dict(n=1, kind="open", state="done", label=job["link"].split("/")[2], site=job["link"].split("/")[2], picture=True, at=stamp(minutes=4)),
    dict(n=2, kind="click", state="done", label="19:00", site=job["link"].split("/")[2], box=dict(x=90, y=80, width=60, height=20), picture=True, at=stamp(minutes=3)),
    dict(n=3, kind="share", state="done", label="2 people with " + job["link"].split("/")[2], site=job["link"].split("/")[2], picture=False, at=stamp(minutes=2))],
    messages=[dict(author="pip", body=job["said"], at=stamp(minutes=2))]) for job in jobs}

PLAN = """# Delivery plan

The kiln arrives on Friday.

## Who needs to be there

- Nora, to sign for it
- Tom, to open the loading door

## Before it arrives

- Confirm the date with the supplier
- Tell the studio the new date
"""


def option(name, price, note, state="open"):
    return dict(id=uid(name), state=state, current=True, observed=stamp(hours=2),
                report=dict(name=name, tradeoff=note, availability="Available", price=price, currency="EUR"))


options = [option("Maple Court", "1480", "Quiet lane, 6 min to the station", "selected"),
           option("River House", "1720", "River view, sleeps five"),
           option("Temple Gate Inn", "1190", "Two rooms, shared bath")]

def question(name, topicId, message, title, mode="single", labels=(), **fields):
    options = dict(options=[dict(id=str(n + 1), label=label) for n, label in enumerate(labels)]) if labels else {}
    return dict(id=uid(name), version=1, kind="question", state="pending", topicId=topicId, messageId=uid(message), title=title, question=dict(mode=mode, **options)) | fields


def approval(name, topicId, group, symbol, title, line, account, state="pending", **fields):
    return dict(id=uid(name), version=1, kind="approval", state=state, topicId=topicId, groupId=uid(group), symbol=symbol, title=title, line=line, account=account,
                **(dict(expiresAt=later(minutes=55)) if state == "pending" else {})) | fields


def elsewhere(name, message, t, *questions):
    return dict(id=uid(name), version=1, kind="elsewhere", state="pending", topicId="main", messageId=uid(message), symbol="terminal", title=t["title"], line=t["project"],
                thread=t, questions=list(questions))


def outcome(state, symbol, title, line, account, result, **fields):
    return approval("outcome-" + state, WEEKEND, "ask-outcomes", symbol, title, line, account, state, result=result, **fields)


MAIL, EVENTS = "Gmail · Studio", "Google Calendar · Studio"
ODD = [dict(code="lookalike", text="bookings@claystudlo.example is almost the same as bookings@claystudio.example, but not the same address. You have never written to it."),
       dict(code="sensitive", text="The text contains what looks like a bank account number.")]
prompts = [
    approval("email", "main", "message-2", "mail", "Send email", "To bookings@claystudlo.example", MAIL, expiresAt=later(hours=22), warnings=ODD),
    approval("hotel-mail", WEEKEND, "ask-hotel", "mail", "Send email", "To lake.hotel@example.org", MAIL, expiresAt=later(hours=23)),
    approval("hotel-event", WEEKEND, "ask-hotel", "calendar", "Delete event", "Paint samples, today 15:00", EVENTS),
    approval("event", KILN, "kiln-request", "calendar", "Add event", "Kiln delivery, Friday 09:00", EVENTS),
    question("area", JAPAN, "area-message", "Which area should we stay in?", labels=["Yanaka, quieter", "Ueno, closer to trains", "Show me both"]),
    question("rooms", WEEKEND, "rooms-message", "Which rooms work for you?", "multiple", ["Garden", "Studio", "Loft"]),
    elsewhere("prices", "prices-message", coding[1], dict(header="Prices", prompt="Some old prices have no currency. What should I do?", many=False,
              options=[dict(label="Assume euros", detail="Matches 96% of the list"), dict(label="Skip those rows", detail="Leaves out 14 items")])),
    elsewhere("photos", "photos-message", coding[2]),
    outcome("running", "mail", "Send email", "To lake.hotel@example.org", MAIL, "Sending…"),
    outcome("done", "mail", "Send email", "To mara@lake.example", MAIL, "Sent at 10:31"),
    outcome("declined", "mail", "Send email", "To lake.hotel@example.org", MAIL, "Not sent"),
    outcome("unknown", "calendar", "Add event", "Ferry to Weggis, Fri 09:10", EVENTS, "It may be in the calendar already. Check before you ask again.",
            links=[dict(kind="web", label="Open calendar", url="https://calendar.google.com/", own=True)]),
    outcome("changed", "calendar", "Delete event", "Paint samples", EVENTS, "Nothing was changed.\nWhen: Sat, 3 May · 15:00 – 15:30 → Sat, 3 May · 17:00 – 17:30", again=True),
    outcome("expired", "mail", "Send email", "To lake.hotel@example.org", MAIL, "Expired at 10:20. Nothing was sent.", again=True),
    # From a newer server. It stays readable.
    dict(id=uid("signature"), version=2, kind="signature", state="waiting", topicId=WEEKEND, title="Sign the rental contract", line="Lake Hotel, garden room"),
]


def mail_details(to, subject, body):
    return dict(fields=[dict(label="From", value="lea@studio.example"), dict(label="To", value=to), dict(label="Subject", value=subject)], effect="Sends one message.",
                edit=dict(label="Message", value=body), exact=dict(account=STUDIO + ".gmail", tool="send_message", arguments=json.dumps(dict(to=to, subject=subject, body=body), indent=2)),
                approve=dict(label="Send"), decline=dict(label="Don’t send"))


def details(id):
    if id == uid(uid("outcome-expired")):  # Asked again.
        id = uid("hotel-mail")
    if id == uid("email"):
        mail = mail_details("bookings@claystudlo.example", "Large kiln on Saturday", "Hi Tom, could you hold the large kiln for me on Saturday from 10:00? The deposit is paid from CH93 0076 2011 6238 5295 7. Thanks, Nora")
        # An app that doesn't know warnings shows them as this field.
        mail["fields"].insert(0, dict(label="Check first", value="\n".join(w["text"] for w in ODD)))
        return mail
    if id == uid("hotel-mail"):
        return mail_details("lake.hotel@example.org", "Garden room on Friday", "Is the garden room free on Friday from 14:00? We are six people.")
    if id == uid("event"):
        return dict(fields=[dict(label="Event", value="Kiln delivery"), dict(label="When", value="Friday, 09:00 to 11:00"), dict(label="Guests", value="Nobody")], effect="Adds one event.",
                    exact=dict(account=STUDIO + ".calendar", tool="create_event", arguments='{"summary": "Kiln delivery"}'), approve=dict(label="Add event"), decline=dict(label="Don’t add"))
    return dict(fields=[dict(label="Event", value="Paint samples"), dict(label="When", value="Sat, 3 May, 15:00 to 15:30"), dict(label="Guests", value="mara@lake.example\nanja@studio.example")],
                effect="Deletes this event and sends a cancellation to both guests.", exact=dict(account=STUDIO + ".calendar", tool="delete_event", arguments='{"eventId": "paint-samples"}'),
                approve=dict(label="Delete event", destructive=True), decline=dict(label="Keep event"))


commands = {}


def decide(command):
    """One question or coding agent, or approvals of one group. Returns the status and the reply."""
    known = commands.get(command["commandId"])
    if known:
        return (200, dict(outcomes=known[1])) if known[0] == command["decisions"] else (409, dict(error="command_conflict"))
    chosen = [(d, next((p for p in prompts if p["id"] == d["id"]), None)) for d in command["decisions"]]
    if len(chosen) == 1 and chosen[0][0]["action"] == "dismiss" and chosen[0][1] and chosen[0][1].get("again"):
        prompts.remove(chosen[0][1])
        return 200, dict(outcomes=[dict(id=chosen[0][1]["id"], state="expired", result="Removed")])
    if len(chosen) == 1 and chosen[0][0]["action"] == "again" and chosen[0][1] and chosen[0][1].get("again"):
        old = chosen[0][1]
        new = {k: v for k, v in old.items() if k not in ("again", "result")} | dict(id=uid(old["id"]), state="pending", expiresAt=later(hours=24))
        prompts[prompts.index(old)] = new
        outcomes = [dict(id=old["id"], state=old["state"], next=new["id"])]
        commands[command["commandId"]] = command["decisions"], outcomes
        return 200, dict(outcomes=outcomes)
    if any(p is None for _, p in chosen):
        return 410, dict(error="prompt_gone")
    if any(p["state"] != "pending" for _, p in chosen):
        return 409, dict(error="prompt_changed")
    if len(chosen) > 1 and len({(p["kind"], p.get("groupId")) for _, p in chosen}) > 1:
        return 422, dict(error="invalid_prompt")
    outcomes = []
    for d, p in chosen:
        if d["action"] == "approve":
            state, result = "done", {"mail": "Sent just now"}.get(p["symbol"], "Done just now")
        elif d["action"] == "answer":
            picked = d.get("selections", [])
            if picked:
                p["question"].update(selected=picked, **(dict(note=d["text"]) if d.get("text") else {}))
            labels = ", ".join(o["label"] for o in p["question"].get("options", []) if o["id"] in picked)
            state, result = "done", "\n".join(part for part in (labels, d.get("text")) if part)
        else:
            state, result = "declined", {"approval": "Not sent" if p.get("symbol") == "mail" else "Nothing was changed", "elsewhere": "Dismissed here"}.get(p["kind"], "You declined")
        p.update(state=state, result=result)
        p.pop("expiresAt", None)
        outcomes.append(dict(id=p["id"], state=state, result=result))
    commands[command["commandId"]] = command["decisions"], outcomes
    return 200, dict(outcomes=outcomes)


def topic(id, title, status, pinned=False, **fields):
    return dict(id=id, title=title, status=status, pinned=pinned, archived=False, rev=1,
                lastReply=max((m["seq"] for m in messages if m.get("topicId") == id), default=None), **fields)


def task(name, topic, state, status=""):
    return dict(id=uid(name), topicId=topic, title=name, status=status or state.capitalize(),
                state=state, rev=1, result=None)


level = "Balanced"
attention = dict(rev=1, hoursSet=True, adaptive=True, days=["mon", "tue", "wed", "thu", "fri"], start="09:00", end="17:00", quietStart="22:00", quietEnd="07:00", loginCodes="hide", researchTeam=True,
                 areas=dict(work=dict(mode="work"), garden_club=dict(mode="personal", digest="Evening")),
                 learned=[dict(id=uid("lead"), text="Prepare client meetings 20 minutes ahead", kind="meeting")])
STUDIO, GARDEN, CODE = "google_0123456789abcdef", "google_fedcba9876543210", "github_0123456789abcdef"
linked = dict(day=dict(mode="vacation", origin="calendar", detail="Lake holiday"),
              accounts=[dict(id=STUDIO + ".calendar", area="work", origin="owner"), dict(id=STUDIO + ".gmail", area="work", origin="learned"),
                        dict(id=GARDEN + ".gmail", area="", origin="none"),
                        dict(id=CODE, area="work", origin="owner", repositories=[dict(name="kim/ferry-times", area="open_source"), dict(name="lake-club/*", area="garden_club")])])


def apps():
    def app(id, service, title, symbol, label):
        return dict(id=id, service=service, title=title, symbol=symbol, label=label, tools=4, reads=3, review=1, poll=True)
    return dict(settings=True, items=[app(STUDIO + ".calendar", "calendar", "Google Calendar", "calendar", "Studio"),
                                      app(STUDIO + ".gmail", "gmail", "Gmail", "envelope", "Studio"), app(GARDEN + ".gmail", "gmail", "Gmail", "envelope", "Garden"),
                                      app(CODE, "github", "GitHub", "chevron.left.forwardslash.chevron.right", "Kim")])


def change_attention(edit):
    mode, area = edit["mode"], edit.get("area", "")
    attention["rev"] += 1
    if mode == "quiet":
        attention.update(quietStart=edit["start"], quietEnd=edit["end"])
    elif mode == "today":
        linked["day"] = dict(mode="vacation", origin="calendar", detail="Lake holiday") if area == "auto" else dict(mode=area, origin="owner")
    elif mode in ("account", "auto_account"):
        for account in linked["accounts"]:
            if account["id"] == edit["account"]:
                account.update(area=area, origin="owner" if mode == "account" else "none")
                if "repositories" in edit:
                    account["repositories"] = sorted(edit["repositories"], key=lambda row: row["name"])
        for name in [area] + [row["area"] for row in edit.get("repositories", [])]:
            if name:
                attention["areas"].setdefault(name, dict(mode="anytime"))


def workspace():
    return dict(
        work=[row for row, _ in work_items()] + [dict(id=j["id"], kind="browser", topicId=WEEKEND, title=j["title"], group="needs" if j["state"] == "waiting" and "expired" not in j else "progress", phase="decide" if j["state"] == "waiting" else "working", line=j["step"], messageId=uid("browser"),
                                                              actions=dict(stop=dict(action="stop_browser", target=j["id"], rev=1), final=True)) for j in jobs if j["state"] in ("waiting", "working")],
        version=clock, paused=False, initiative=level, attention=attention,
        notificationAreas=[dict(id=uid("sender"), source=STUDIO, label="kim@example.org", area="personal")],
        deliveryRules=[dict(id=uid("rule"), connector="github", scope="all", delivery="sunday", rev=1)],
        links=[dict(id=uid("link"), topicId=KILN, kind="person", title="Kim", reference="kim@example.org", source="", rev=1)], identity=dict(name="Pip", color="Lake", rev=1), hiddenTips=["home", "plan", "promise"],
        topics=[topic(JAPAN, "Japan in April", "Choosing where to stay", True, goal="Four people, 10 nights, about €6,000 without flights"),
                topic(KILN, "Kiln delivery", "Arrives on Friday"), topic(HOME, "Home", ""), topic(TAX, "Tax return", "One receipt missing"),
                topic(WEEKEND, "Weekend in Lucerne", "Planning Friday")],
        tasks=[task("Compare Tokyo hotels", JAPAN, "running"), task("Find the March train ticket", TAX, "open"),
               task("Tell the studio the new date", KILN, "open")],
        snoozes=snoozes, widgets=[coding_card(t) for t in coding],
        browserWork=jobs,
        # Three accounts of one service with the same name, as a real server can return them.
        connections=[dict(id=f"google_00000000000000{n}", name="Google Workspace", status="online", gaps=0, readAt=stamp(minutes=4))
                     for n in ("a1", "b2", "c3")],
        highlights=[dict(id=uid("research-done"), topicId=JAPAN, kind="research", date=stamp(minutes=70),
                         body="Three places to stay in Kyoto fit your budget. Maple Court is the quietest."),
                    dict(id=uid("window"), topicId=HOME, kind="connector", date=stamp(minutes=1600),
                         body="The study window was open for 10 minutes while nobody was home.")],
        documents=[dict(id=uid("plan"), topicId=KILN, title="Delivery plan", body=None, rev=4, current=4, saved=stamp(minutes=83)),
                   dict(id=uid("receipts"), topicId=TAX, title="Receipts 2026", body=None, rev=2, current=2, saved=stamp(days=30))],
        shortlists=[dict(id=uid("hotels"), topicId=JAPAN, messageId=uid("shortlist-message"), title="Places to stay in Kyoto",
                         category="hotel", basis="total", rev=1, options=options)],
        schedules=[dict(id=uid("research"), topicId=JAPAN, kind="research", detail="Compare hotels for four near Ueno and Yanaka",
                        cadence="once", zone="Europe/Zurich", dueAt=stamp(minutes=60), rev=1, running=True, stopWhen=None, expiresAt=None,
                        checksLeft=None, parts=["Yanaka", "Ueno"], finishedParts=1)],
        commitments=[dict(id=uid("hotel"), topicId="main", origin=uid("message-1"), title="Get Lake Hotel’s confirmation", state="waiting",
                          dueAt=later(days=2), rev=1, waitingOn="other", source=None, cue=None, notice=None, evidence=None)])


# The task list. A real server derives it from the records above on every read.
def step(kind, line, **ago):
    return dict(at=stamp(**ago), kind=kind, line=line)


work = [
    dict(id=uid("receipts-task"), kind="task", topicId=TAX, title="Collect the 2026 receipts", group="needs", phase="ready", line="11 ready, 1 missing", messageId=uid("receipts-message"),
         detail="It isn’t confirmed that this is complete.", doneWhen="Every receipt on the list has a source", unconfirmed=True, documentIds=[uid("receipts")],
         result="I found 11 of the 12 receipts in two mailboxes. The March train ticket is missing.",
         log=[step("result", "11 ready, 1 missing", hours=2), step("started", "Started", days=1, hours=2)], can=["done"]),
    dict(id=uid("Compare Tokyo hotels"), kind="task", topicId=JAPAN, title="Compare Tokyo hotels", group="progress", phase="working", line="Reading reviews near Ueno",
         doneWhen="Three hotels for four people have a price and cancellation terms",
         log=[step("progress", "Finished Yanaka, 4 hotels fit", minutes=2), step("started", "Started", minutes=6)], can=["stop"]),
    dict(id=uid("hotel"), kind="commitment", topicId="main", title="Get Lake Hotel’s confirmation", group="progress", phase="waiting", line="No reply yet", next=dict(days=2),
         messageId=uid("message-1"), detail="Each new message is checked. If nothing arrives by then, you’re asked.", doneWhen="An email from the hotel names 4 January and the Garden room",
         log=[step("sent", "Sent it", days=1, hours=1), step("answered", "You approved it", days=1, hours=1, minutes=1), step("started", "Drafted the email", days=1, hours=1, minutes=4)], can=["stop", "done"]),
    dict(id=uid("invoices"), kind="schedule", topicId="main", title="Keep invoices paid on time", group="progress", phase="waiting", line="Nothing new last time", repeat="weekly", next=dict(days=3),
         detail="You only hear about it when there is something new.", log=[step("progress", "Checked, nothing new", days=4), step("result", "Sent you an update", days=11)], can=["stop"]),
    dict(id=uid("Find the March train ticket"), kind="task", topicId=TAX, title="Find the March train ticket", group="todo", phase="todo", log=[], can=["start", "done", "stop"]),
    dict(id=uid("Tell the studio the new date"), kind="task", topicId=KILN, title="Tell the studio the new date", group="todo", phase="todo", log=[], can=["start", "done", "stop"]),
    dict(id=uid("dentist-task"), kind="task", topicId="main", title="Book the dentist", group="closed", phase="done", log=[step("done", "Done", days=2)], can=["reopen"]),
]
ACTIONS = dict(task=dict(stop="cancel", reopen="reopen", done="complete", start="run"), commitment=dict(stop="cancel_commitment", reopen="reopen_commitment", done="complete_commitment"),
               schedule=dict(stop="cancel_schedule", reopen="resume_schedule"))


def work_items():
    asks = [dict(id="work-" + p["id"], kind="prompt", topicId=p["topicId"], title=p["title"], group="needs", phase="decide", messageId=p["messageId"], promptId=p["id"],
                 line="Has a question for you" if p["kind"] == "question" else "Waits in T3 Code", log=[step("started", "Asked you", minutes=17)])
            for p in prompts if p["state"] == "pending" and p["kind"] != "approval"]
    rows = []
    for w in asks + work:
        row = {k: v for k, v in w.items() if k not in ("log", "can", "detail", "doneWhen", "unconfirmed", "documentIds", "result", "next")}
        if "next" in w and w["group"] == "progress":
            row["nextAt"] = later(**w["next"])
        row["actions"] = {name: dict(action="accept_task" if name == "done" and w["phase"] == "ready" else ACTIONS[w["kind"]][name], target=w["id"], rev=w.get("rev", 1)) for name in w.get("can", [])}
        rows.append((row, w))
    order = ["needs", "progress", "todo", "closed"]
    return sorted(rows, key=lambda pair: order.index(pair[0]["group"]))


def work_detail(id):
    for row, w in work_items():
        if row["id"] == id:
            return dict(item=row, log=w["log"], **{k: w[k] for k in ("detail", "doneWhen", "unconfirmed", "documentIds", "result") if w.get(k)})


def change_work(action, target):
    for w in work:
        if w["id"] != target or action not in [*ACTIONS[w["kind"]].values(), "accept_task"]:
            continue
        w.setdefault("before", {k: w.get(k) for k in ("group", "phase", "line", "can", "detail")})
        name = next((n for n, a in ACTIONS[w["kind"]].items() if a == action), "done")
        if name == "stop":
            w.update(group="closed", phase="stopped", line="Stopped", can=["reopen"], detail="")
            w["log"].insert(0, step("stopped", "You stopped it", minutes=0))
        elif name == "done":
            w.update(group="closed", phase="done", line=None, can=["reopen"])
            w["log"].insert(0, step("done", "Done", minutes=0))
        elif name == "start":
            w.update(group="progress", phase="working", line="Starting", can=["stop"])
            w["log"].insert(0, step("started", "You started it", minutes=0))
        elif name == "reopen":
            w.update(w.pop("before"))
            w["log"].insert(0, step("reopened", "You reopened it", minutes=0))
        w["rev"] = w.get("rev", 1) + 1


def item(name, kind, group, title, when=None, project=None):
    return dict(id=uid(name), kind=kind, topicId="main", group=group, title=title, project=project, when=when, rev=1, moves=None)


def day_plan():
    waiting = [item(p["id"], "decision", "needs", p["title"]) | dict(id=p["id"]) for p in prompts if p["state"] == "pending"]
    return dict(day=NOW.date().isoformat(), zone="Europe/Zurich", ends=later(hours=6),
                items=waiting + [item("dentist", "calendar", "needs", "Dentist at 16:30"),
                                 item("Tell the studio the new date", "task", "first", "Tell the studio the new date", "Today", "Kiln delivery"),
                                 item("Find the March train ticket", "task", "later", "Find the March train ticket", None, "Tax return")],
                capacity=dict(known=True, free=90, needed=45, blocks=[
                    dict(id=uid("Tell the studio the new date"), topicId=KILN, title="Tell the studio the new date", basis="Estimated from similar tasks",
                         rev=1, minutes=15, start=later(hours=1)),
                    dict(id=uid("Find the March train ticket"), topicId=TAX, title="Find the March train ticket", basis="Your estimate",
                         rev=1, minutes=30, start=None)]),
                brief=dict(period="evening", refresh=later(hours=5), changes=["Delivery plan, version 4"], finished=["Book the dentist"],
                           upcoming=["Kiln arrives, 09:00", "Lake Hotel should confirm by noon"]))


class Review(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, value, status=200):
        data = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def page(self, rows=(), more=False, **fields):
        self.reply(dict(chatId="main", mode="codex", messages=list(rows), more=more, replyChanges=[], pushEnabled=False,
                        capabilities=dict(contract="1.15.0", features=["imageThumbnails", "multipleImages", "browserDecisions"],
                                          prompts=dict(question=1, approval=1, elsewhere=1)), **fields))

    def do_GET(self):
        url = urlsplit(self.path)
        query = {key: value[0] for key, value in parse_qs(url.query).items()}
        if self.headers["Authorization"] != "Bearer " + TOKEN:
            return self.send_error(401)
        with lock:
            if url.path == "/v1/chat":
                rows = messages
                if "after" in query:
                    rows = [m for m in messages if m["seq"] > int(query["after"])]
                elif "before" in query:
                    rows = [m for m in messages if m["seq"] < int(query["before"])]
                return self.page(rows, workspace=workspace(), prompts=dict(items=prompts))
            if url.path == "/v1/chat/browser":
                return self.reply(dict(enabled=True))
            if url.path.startswith("/v1/chat/browser/runs/"):
                id, *rest = url.path.split("/")[5:]
                if rest:
                    return self.reply(dict(n=int(rest[1]), data=b64encode(pictures[uid("page")]).decode()))
                job = next(j for j in jobs if j["id"] == id)
                return self.reply(dict(id=id, title=job["title"], state=job["state"], **threads[id]))
            if url.path == "/v1/chat/apps":
                return self.page(apps=apps(), linked=linked)
            if url.path.startswith("/v1/chat/prompts/"):
                found = next((p for p in prompts if p["id"] == url.path.rsplit("/", 1)[1]), None)
                if not found:
                    return self.reply(dict(error="prompt_gone"), 410)
                return self.page(prompt=found | (dict(details=details(found["id"])) if found["kind"] == "approval" and found["state"] == "pending" else {}))
            if url.path.startswith("/v1/chat/work/"):
                found = work_detail(url.path.rsplit("/", 1)[1])
                return self.page(work=found) if found else self.send_error(409)
            if url.path == "/v1/chat/today":
                return self.page(today=day_plan())
            if url.path == "/v1/chat/activity":
                return self.page(activity=dict(day=NOW.date().isoformat(), timeZone="Europe/Zurich", quiet=False, backgroundRuns=2,
                                               scheduleRuns=2, connectorRuns=5, updatesUsed=1, scheduledAI=True, connectorChecks=True, reported=0, tokens=0, waitingInputs=0, items=[]))
            if url.path.startswith("/v1/chat/documents/"):
                id = url.path.rsplit("/", 1)[1]
                plan = id == uid("plan")
                rev = int(query.get("rev", 4 if plan else 2))
                return self.page(document=dict(id=id, topicId=KILN if plan else TAX, title="Delivery plan" if plan else "Receipts 2026",
                                               body=PLAN if plan else "# Receipts 2026\n\n11 of 12 receipts.", rev=rev, current=4 if plan else 2,
                                               saved=stamp(minutes=83)))
        self.send_error(404)

    def do_POST(self):
        global clock, level
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path == "/v1/pair":
            return self.reply(dict(token=TOKEN))
        if self.headers["Authorization"] != "Bearer " + TOKEN:
            return self.send_error(401)
        if self.path == "/v1/chat/prompts":
            sleep(1.2)  # Long enough to see that it is on its way.
        with lock:
            if self.path == "/v1/chat/prompts":
                clock += 1
                status, answer = decide(body)
                return self.reply(answer, status)
            if self.path == "/v1/chat":
                sent = say("owner", body["body"], 0, body.get("topicId"), state="completed")
                sent["id"] = body["commandId"]
                files = ([dict(body["file"], id=body["commandId"])] if "file" in body else []) + body.get("moreImages", [])
                for file in files:
                    preview = uploads.pop((file["id"], True), None)
                    pictures[file["id"]] = uploads.pop((file["id"], False))
                    assert sha256(pictures[file["id"]]).hexdigest() == file["digest"]
                    file.update(topicId=body.get("topicId", "main"), rev=1)
                    if preview:
                        previews[file["id"]] = preview
                        file["thumbnailSize"] = len(preview)
                if files:
                    sent["file"] = files[0]
                if files[1:]:
                    sent["moreImages"] = files[1:]
                if body.get("quoteId"):
                    quoted = next(m for m in messages if m["id"] == body["quoteId"])
                    sent["quote"] = dict(id=quoted["id"], seq=quoted["seq"], text=quoted["body"])
                say("assistant", "Got it. I’ll add that here and let you know if anything changes.", 0, body.get("topicId"), replyTo=sent["id"])
                return self.page([sent])
            if self.path == "/v1/chat/files/put":
                key = body["id"], body.get("preview", False)
                uploads[key] = (b"" if body["part"] == 0 else uploads[key]) + b64decode(body.pop("data"))
                return self.page(part=body)
            if self.path == "/v1/chat/files/get" and body["id"] in pictures:
                start = body["part"] * 65536
                data = previews.get(body["id"]) if body.get("thumbnail") else None
                return self.page(part=dict(id=body["id"], chatId=body["chatId"], topicId=body["topicId"], part=body["part"], thumbnail=body.get("thumbnail", False),
                                           data=b64encode((data or pictures[body["id"]])[start:start + 65536]).decode()))
            if self.path.startswith("/v1/chat/browser/runs/"):
                clock += 1
                id, kind = self.path.split("/")[5:]
                job = next(j for j in jobs if j["id"] == id)
                if kind == "form" and body["values"].get("f2", "").startswith("0000"):
                    return self.reply(dict(state="problem", message="The page doesn’t accept “Phone”. Check it, or fill it in on the page."))
                if kind == "message":
                    threads[id]["messages"].append(dict(author="you", body=body["text"], at=stamp()))
                asked, form = job.get("question"), job.get("form")
                if asked:
                    job["decided"] = ("You chose " if body["text"] in asked.get("choices", []) else "You answered ") + body["text"]
                elif form and kind == "decide":
                    if body.get("form") != form["id"]:
                        return self.reply(dict(error="conflict"), 409)
                    job["decided"] = f"You declined “{form['button']}”"
                elif form:
                    job["decided"], job["private"] = f"You signed in to {form['site']}" if form["signIn"] else f"You approved “{form['button']}”", True
                for key in ("form", "question", "said", "expired"):
                    job.pop(key, None)
                job.update(state="working", step="Continues", doing="Preparing the table", updated=stamp())
                return self.reply(dict(state="sent"))
            if self.path == "/v1/chat/work":
                clock += 1
                for job in jobs:
                    if body["action"] == "stop_browser" and job["id"] == body["target"]:
                        job.update(state="stopped", step="Stopped")
                if body["action"] == "initiative":
                    level = body["title"]
                if body["action"] == "login_codes":
                    attention.update(rev=attention["rev"] + 1, loginCodes=body["status"])
                if body["action"] == "set_attention":
                    change_attention(body["attention"])
                change_work(body["action"], body.get("target"))
                if body["action"] in ("snooze", "unsnooze"):
                    snoozes[:] = [s for s in snoozes if s["target"] != body.get("target")]
                    if body["action"] == "snooze":
                        snoozes.append(dict(target=body["target"], kind=body.get("status"), until=body.get("at") or later(hours=1)))
                    return self.page(workspace=workspace())
                if body["action"] in ("select_option", "choose_option"):
                    for choice in options:
                        choice["state"] = "selected" if choice["id"] == body.get("target") else "open"
                return self.page(workspace=workspace())
        self.send_error(404)


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8791
    with ThreadingHTTPServer(("127.0.0.1", port), Review) as server:
        print(f"WB1|http://127.0.0.1:{port}|{'A' * 26}", flush=True)
        server.serve_forever()
