// Tests for the banner relay's logic. The parts that need VS Code, reading
// the box's file and running the Mac's scripts, are left to a real window.

import assert from "node:assert/strict";
import { test } from "node:test";

import {
    boxFromAuthority,
    isBox,
    lastLines,
    lockLine,
    mayRelay,
    queueFromFolders,
    relayTurn,
    startedLine,
    stateFile,
} from "../src/relay.ts";

test("an SSH connection gives the host as the box", () => {
    assert.equal(boxFromAuthority("ssh-remote+devbox"), "devbox");
});

test("a tunnel connection keeps its prefix, so a click looks for a tunnel window", () => {
    assert.equal(boxFromAuthority("tunnel+devbox-tunnel"), "tunnel+devbox-tunnel");
});

test("any other connection, or none, gives no box", () => {
    assert.equal(boxFromAuthority(undefined), undefined);
    assert.equal(boxFromAuthority("wsl+Ubuntu"), undefined);
    assert.equal(boxFromAuthority("dev-container+abc"), undefined);
});

test("a box name that could reach a program as an option or command is refused", () => {
    assert.equal(boxFromAuthority("ssh-remote+-oProxyCommand=x"), undefined);
    assert.equal(boxFromAuthority("ssh-remote+box;reboot"), undefined);
    assert.equal(isBox("tunnel+-x"), false);
    assert.equal(isBox("devbox"), true);
});

test("the queue is found under the home of an open remote folder", () => {
    assert.equal(
        queueFromFolders(["/home/dev/github/turva-5"]),
        "/home/dev/.local/state/quill-notify/banners.jsonl",
    );
    assert.equal(queueFromFolders(["/root/work"]), "/root/.local/state/quill-notify/banners.jsonl");
});

test("with no folder under a home, there is no queue", () => {
    assert.equal(queueFromFolders([]), undefined);
    assert.equal(queueFromFolders(["/srv/app", "/tmp"]), undefined);
});

test("only the last lines are passed on, blank ones dropped", () => {
    assert.deepEqual(lastLines("a\nb\n\nc\nd\n", 2), ["c", "d"]);
    assert.deepEqual(lastLines("", 20), []);
});

test("a window may relay when there is no lock, or the lock is its own", () => {
    assert.equal(mayRelay(undefined, "me", 1000, 15000), true);
    assert.equal(mayRelay(lockLine("me", 0), "me", 1000, 15000), true);
});

test("another window's fresh lock keeps this one out", () => {
    assert.equal(mayRelay(lockLine("other", 10_000), "me", 20_000, 15_000), false);
});

test("another window's stale or unreadable lock is taken over", () => {
    assert.equal(mayRelay(lockLine("other", 0), "me", 20_000, 15_000), true);
    assert.equal(mayRelay("rubbish", "me", 20_000, 15_000), true);
});

// One relay round for a window: it reads the queue or fails to, then takes
// its turn, writing the lock as extension.ts does when it relays.
type Lock = { line: string | undefined };

function round(lock: Lock, me: string, readOk: boolean, now: number): boolean {
    const turn = relayTurn(readOk, lock.line, me, now, 15_000);

    if (turn === "relay") {
        lock.line = lockLine(me, now);
    }

    return turn === "relay";
}

test("a window that cannot read the queue never takes the lock", () => {
    const lock: Lock = { line: undefined };

    assert.equal(round(lock, "dead", false, 0), false);
    assert.equal(lock.line, undefined);
});

test("a window that cannot read the queue never refreshes its own lock", () => {
    const lock: Lock = { line: lockLine("dead", 0) };

    assert.equal(round(lock, "dead", false, 3_000), false);
    assert.equal(lock.line, lockLine("dead", 0));
});

test("a working window relays on its first tick beside one that cannot reach the box", () => {
    const lock: Lock = { line: undefined };

    round(lock, "dead", false, 0);
    assert.equal(round(lock, "working", true, 1_000), true);
    assert.equal(lock.line, lockLine("working", 1_000));
});

test("once a window loses the box, a working one relays when its last lock goes stale", () => {
    const lock: Lock = { line: lockLine("dead", 0) };
    let relayedAt: number | undefined;

    for (let now = 3_000; now <= 30_000 && relayedAt === undefined; now += 3_000) {
        round(lock, "dead", false, now);
        if (round(lock, "working", true, now)) {
            relayedAt = now;
        }
    }

    assert.equal(relayedAt, 18_000);
});

test("a working window holding the lock keeps its turn", () => {
    const lock: Lock = { line: undefined };

    for (let now = 0; now <= 30_000; now += 3_000) {
        assert.equal(round(lock, "first", true, now), true);
        assert.equal(round(lock, "second", true, now + 1_000), false);
    }
});

test("a window that has read the queue still steps aside for a fresh lock", () => {
    assert.equal(relayTurn(true, lockLine("other", 10_000), "me", 20_000, 15_000), "step-aside");
    assert.equal(relayTurn(false, undefined, "me", 0, 15_000), "unreachable");
});

test("the shown record is shared with Quill Medical's listener when it is installed", () => {
    assert.equal(stateFile("/Users/m", true), "/Users/m/Library/Caches/quill-notifier/last-shown");
});

test("otherwise the shown record is shared with this repository's listener", () => {
    assert.equal(stateFile("/Users/m", false), "/Users/m/Library/Caches/turva-notifier/last-shown");
});

test("the Output panel's first line names the version that started", () => {
    assert.equal(startedLine("0.2.1"), "Banner relay 0.2.1 started.");
});

test("a version that is missing or not a plain version is called unknown", () => {
    assert.equal(startedLine(undefined), "Banner relay started, version unknown.");
    assert.equal(startedLine(21), "Banner relay started, version unknown.");
    assert.equal(startedLine("0.2.1\nNo banner scripts"), "Banner relay started, version unknown.");
});
