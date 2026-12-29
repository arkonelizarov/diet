"""Drives the stand-in from main.swift as Claude Code would, and checks what is left. Run by scripts/test-mcp-process.sh."""
import json, os, signal, struct, subprocess, sys, time, zlib

work = sys.argv[1]
program = os.path.join(work, "mcp-process")
failures = []


def check(condition, what):
    print(("ok   " if condition else "FAIL ") + what)
    if not condition:
        failures.append(what)


def png(path, size=1024):
    """A gradient with many colors, so that compressing it takes a while."""
    rows = b"".join(b"\0" + bytes((x * 255 // size, y * 255 // size, (x ^ y) & 255, 255) [i] for x in range(size) for i in range(4))
                    for y in range(size))
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    with open(path, "wb") as file:
        file.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
                   + chunk(b"IDAT", zlib.compress(rows, 1)) + chunk(b"IEND", b""))


def message(id, method, params=None):
    body = {"jsonrpc": "2.0", "id": id, "method": method}
    if params is not None:
        body["params"] = params
    return (json.dumps(body) + "\n").encode()


START = message(1, "initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "check", "version": "1"}})


def call(id, tool, arguments):
    return message(id, "tools/call", {"name": tool, "arguments": arguments})


def start():
    return subprocess.Popen([program, "--mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def workers():
    found = subprocess.run(["pgrep", "-f", program + " --mcp"], capture_output=True, text=True).stdout.split()
    return [int(pid) for pid in found]


def wait_gone(limit=20):
    end = time.time() + limit
    while time.time() < end:
        if not workers():
            return True
        time.sleep(0.1)
    return False


def only_protocol(out, what):
    lines = [line for line in out.decode(errors="replace").split("\n") if line]
    fine = all(json.loads(line).get("jsonrpc") == "2.0" for line in lines)
    check(fine, what + ": stdout holds only protocol messages")
    return [json.loads(line) for line in lines]


def leftovers(folder):
    return [name for name in os.listdir(folder) if name.startswith(".diet-")] if os.path.isdir(folder) else []


def whole(folder):
    """Every PNG in the folder is complete: it ends with IEND."""
    names = [name for name in os.listdir(folder) if name.endswith(".png")] if os.path.isdir(folder) else []
    return names, all(open(os.path.join(folder, name), "rb").read()[-8:-4] == b"IEND" for name in names)


image = os.path.join(work, "gradient.png")
png(image)

# 1. SIGKILL of the first process in the middle of compressing, then Claude closes the input.
for case, wait in (("killed before it began", 600), ("killed while compressing", 0)):
    folder = os.path.join(work, "out-" + str(wait))
    process = start()
    process.stdin.write(START + call(2, "slow_compress", {"file": image, "folder": folder, "wait": wait}))
    process.stdin.flush()
    time.sleep(0.3)
    process.kill()
    process.stdin.close()
    check(wait_gone(), case + ": the second process ends")
    names, complete = whole(folder)
    check(complete and not leftovers(folder), case + ": no half copy and no temporary file (%d copies)" % len(names))
    if wait:
        check(not names, case + ": nothing new began after the input closed")

# 2. The input closes while an action runs: what has begun is finished and answered.
folder = os.path.join(work, "out-closed")
process = start()
process.stdin.write(START + call(2, "slow_compress", {"file": image, "folder": folder, "wait": 200})
                    + call(3, "slow_compress", {"file": image, "folder": folder, "wait": 0}))
process.stdin.close()
out, err = process.communicate(timeout=60)
answers = only_protocol(out, "input closed")
check([answer.get("id") for answer in answers] == [1, 2], "input closed: the call that had begun is answered, the next one never begins")
names, complete = whole(folder)
check(complete and not leftovers(folder) and len(names) <= 1, "input closed: no half copy, no temporary file")
check(wait_gone(), "input closed: the second process ends")

# 3. SIGINT, then SIGTERM after 100 ms, as Claude Code does: the action that has begun is not cut in half.
folder = os.path.join(work, "out-signals")
process = start()
process.stdin.write(START + call(2, "slow_compress", {"file": image, "folder": folder, "wait": 100}))
process.stdin.flush()
time.sleep(0.3)
process.send_signal(signal.SIGINT)
time.sleep(0.1)
process.send_signal(signal.SIGTERM)
time.sleep(0.4)
process.kill()
process.stdin.close()
check(wait_gone(), "signals: the second process ends")
names, complete = whole(folder)
check(complete and not leftovers(folder), "signals: no half copy, no temporary file")

# 4. Three writers of one list at once: two programs and a stand-in for the open app.
history = os.path.join(work, "history")
processes = [start() for _ in range(3)]
for number, process in enumerate(processes):
    process.stdin.write(START + call(2, "add_entries", {"folder": history, "count": 40, "name": "w%d" % number}))
    process.stdin.close()
added = 0
for number, process in enumerate(processes):
    out, err = process.communicate(timeout=60)
    for answer in only_protocol(out, "writer %d" % number):
        added += answer.get("result", {}).get("structuredContent", {}).get("added", 0)
entries = json.load(open(os.path.join(history, "history.json")))
check(added == 120 and len(entries) == 120, "three writers: all 120 entries are kept (%d answered, %d in the list)" % (added, len(entries)))
check(sorted(os.listdir(history)) == ["history.json", "history.lock"], "three writers: no temporary file")
mode = os.stat(os.path.join(history, "history.json")).st_mode & 0o777
check(mode == 0o600, "three writers: the list is readable by its owner only (%o)" % mode)

# 5. Nothing but protocol on stdout, whatever comes in.
process = start()
noise = START + b"not json\n" + bytes(range(256)) + b"\n" + b"\xff\xfe\n" + b"[]\n" + b"{\"jsonrpc\":\"2.0\",\"id\":9,\"method\":\"tools/list\"}\n"
out, err = process.communicate(noise, timeout=30)
only_protocol(out, "noise")

print("%d failed" % len(failures) if failures else "all passed")
sys.exit(1 if failures else 0)
