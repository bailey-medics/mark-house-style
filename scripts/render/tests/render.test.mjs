// Tests for render.mjs. Each check is proved by a page that should fail it,
// and, where a check could flag everything, by a page that should pass it.
//
// They need a real browser, so RENDER_PLAYWRIGHT_FROM must name a folder
// with Playwright installed, such as a Turva checkout's frontend/. Without
// it the tests fail rather than skip, so a missing browser never reads as
// green. `just render-test` runs them.

import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import path from "node:path";
import { after, before, describe, test } from "node:test";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";

import {
    addressFor,
    checkOutFolder,
    findingCount,
    loadPlaywright,
    parseArguments,
    render,
    slugFor,
} from "../render.mjs";

const from = process.env.RENDER_PLAYWRIGHT_FROM ?? "";
const here = path.dirname(fileURLToPath(import.meta.url));
const script = path.join(here, "..", "render.mjs");

const PAGES = {
    "overflow.html": `<!doctype html><meta name="viewport" content="width=device-width">
        <body style="margin:0"><div id="wide" style="width:600px;height:40px;background:#ccc">wide</div></body>`,
    "fits.html": `<!doctype html><meta name="viewport" content="width=device-width">
        <body style="margin:0"><p>Short text that wraps.</p></body>`,
    "no-focus.html": `<!doctype html><style>button:focus{outline:none}</style>
        <body><button>Hidden focus</button></body>`,
    "focus.html": `<!doctype html><style>button:focus-visible{outline:3px solid blue}</style>
        <body><button>Seen focus</button><a href="#x">A link</a></body>`,
    "inert.html": `<!doctype html><body><button>Reachable</button>
        <div inert><button>Behind inert</button></div></body>`,
    "radios.html": `<!doctype html><style>input:focus-visible,button:focus-visible{outline:3px solid blue}</style>
        <body><label><input type="radio" name="choice" value="a">A</label>
        <label><input type="radio" name="choice" value="b">B</label>
        <label><input type="radio" name="choice" value="c">C</label>
        <label><input type="radio" name="other" value="x">X</label>
        <label><input type="radio" name="other" value="y">Y</label>
        <button>After the choices</button></body>`,
    "unnamed.html": `<!doctype html><style>button:focus-visible{outline:3px solid blue}</style>
        <body><button></button></body>`,
    "errors.html": `<!doctype html><body><p>Errors</p><script>
        console.error("something broke");
        fetch("/missing.json");
        </script></body>`,
    "scheme.html": `<!doctype html><body><p>Scheme</p><script>
        console.error("stored=" + localStorage.getItem("colour-key")
            + " query=" + new URLSearchParams(location.search).get("globals")
            + " prefers=" + (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light"));
        </script></body>`,
    "tall.html": `<!doctype html><meta name="viewport" content="width=device-width">
        <body style="margin:0"><div style="height:2000px">tall</div>
        <footer style="position:fixed;bottom:0;left:0;right:0;height:50px;background:#000"></footer></body>`,
    "abort-retried.html": `<!doctype html><body><p>Retried</p><script>
        const first = new AbortController();
        fetch("/slow.json", { signal: first.signal }).catch(() => {});
        setTimeout(() => { first.abort(); fetch("/slow.json"); }, 100);
        </script></body>`,
    "abort-lost.html": `<!doctype html><body><p>Lost</p><script>
        const only = new AbortController();
        fetch("/slow.json?lost", { signal: only.signal }).catch(() => {});
        setTimeout(() => only.abort(), 100);
        </script></body>`,
    "signed-in.html": `<!doctype html><body><script>
        if (!document.cookie.includes("session=yes")) console.error("not signed in");
        </script></body>`,
};

let server;
let base;
let site;
let out;

function pngHeight(file) {
    return readFileSync(file).readUInt32BE(20);
}

async function renderOne(page, extra = {}) {
    const folder = mkdtempSync(path.join(out, "run-"));
    const options = {
        ...parseArguments(["--from", from, "--out", folder, "--widths", "320", "--schemes", "light", "--zoom", "0", `${base}/${page}`]),
        ...extra,
    };
    const { results } = await render(options);

    return results[0];
}

before(async () => {
    assert.ok(from, "Set RENDER_PLAYWRIGHT_FROM to a folder with Playwright installed, such as a Turva checkout's frontend/.");

    site = mkdtempSync(path.join(tmpdir(), "render-site-"));
    out = mkdtempSync(path.join(tmpdir(), "render-out-"));
    for (const [name, html] of Object.entries(PAGES)) {
        writeFileSync(path.join(site, name), html);
    }

    server = createServer((request, response) => {
        const name = new URL(request.url, "http://x").pathname.slice(1);
        if (name === "slow.json") {
            setTimeout(() => response.writeHead(200, { "content-type": "application/json" }).end("{}"), 1000);
            return;
        }
        if (!PAGES[name]) {
            response.writeHead(404).end("missing");
            return;
        }
        response.writeHead(200, { "content-type": "text/html" }).end(readFileSync(path.join(site, name)));
    });
    await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
    base = `http://127.0.0.1:${server.address().port}`;
});

after(() => {
    server?.close();
    rmSync(site, { recursive: true, force: true });
    rmSync(out, { recursive: true, force: true });
});

describe("arguments", () => {
    test("--from, --out and an address are required", () => {
        assert.throws(() => parseArguments(["--out", "/tmp/x", "http://a"]), /--from is required/);
        assert.throws(() => parseArguments(["--from", "x", "http://a"]), /--out is required/);
        assert.throws(() => parseArguments(["--from", "x", "--out", "/tmp/x"]), /at least one address/);
    });

    test("a bad value is refused, not guessed", () => {
        assert.throws(() => parseArguments(["--from", "x", "--out", "y", "--widths", "320,abc", "http://a"]), /whole number/);
        assert.throws(() => parseArguments(["--from", "x", "--out", "y", "--schemes", "sepia", "http://a"]), /light and dark/);
        assert.throws(() => parseArguments(["--from", "x", "--out", "y", "--motion", "slow", "http://a"]), /reduce or full/);
        assert.throws(() => parseArguments(["--from", "x", "--out", "y", "--tab-limit", "0", "http://a"]), /at least 1/);
        assert.throws(() => parseArguments(["--from", "x", "--out", "y", "--zoom"]), /needs a value/);
        assert.throws(() => parseArguments(["--from", "x", "--out", "y", "--colour", "dark", "http://a"]), /Unknown flag/);
        assert.throws(() => parseArguments(["--from", "x", "--out", "y", "localhost:5173"]), /not an http/);
    });

    test("the defaults are the views a review asks for", () => {
        const options = parseArguments(["--from", "x", "--out", "y", "http://a"]);
        assert.deepEqual(options.widths, [320, 390, 768, 1440]);
        assert.deepEqual(options.schemes, ["light", "dark"]);
        assert.equal(options.zoom, 1280);
        assert.equal(options.motion, "reduce");
    });

    test("a Storybook global is added to the address for each scheme", () => {
        assert.equal(addressFor("http://s/iframe.html?id=a--b", "dark", "colorScheme"), "http://s/iframe.html?id=a--b&globals=colorScheme:dark");
        assert.equal(addressFor("http://s/page", "light", "colorScheme"), "http://s/page?globals=colorScheme:light");
        assert.equal(addressFor("http://s/page", "dark", ""), "http://s/page");
    });

    test("an address becomes a safe folder name", () => {
        assert.equal(slugFor("http://a/files/../x?y=1", 0), "01-x-y-1");
        assert.equal(slugFor("http://a/", 2), "03-root");
    });
});

describe("where the pictures go", () => {
    test("--out inside the repository it is run from is refused", () => {
        const inside = path.join(here, "pictures");
        assert.throws(() => checkOutFolder(inside, tmpdir()), /inside the repository/);
    });

    test("--out inside the repository being rendered is refused", () => {
        assert.throws(() => checkOutFolder(path.join(from, "pictures"), from), /inside the repository/);
    });

    test("--out outside both is used", () => {
        assert.equal(checkOutFolder(out, from), path.resolve(out));
    });

    test("a folder without Playwright fails, naming the folder", () => {
        assert.throws(() => loadPlaywright(site), /Playwright is not installed in/);
    });
});

describe("measurements", () => {
    test("sideways overflow at 320 is found, with the element that causes it", async () => {
        const result = await renderOne("overflow.html");
        const view = result.schemes[0].views[0];
        assert.equal(view.overflow.scrollWidth, 600);
        assert.match(view.overflow.elements.join(" "), /div#wide reaches 600px/);
    });

    test("a page that fits has no overflow", async () => {
        const result = await renderOne("fits.html");
        assert.equal(result.schemes[0].views[0].overflow, null);
    });

    test("a focus that cannot be seen is flagged", async () => {
        const result = await renderOne("no-focus.html");
        const keyboard = result.schemes[0].keyboard;
        assert.equal(keyboard.stops.length, 1);
        assert.equal(keyboard.stops[0].visible, false);
        assert.match(keyboard.flags.join(" "), /shows no visible focus/);
    });

    test("a focus that can be seen is not flagged", async () => {
        const result = await renderOne("focus.html");
        const keyboard = result.schemes[0].keyboard;
        assert.deepEqual(keyboard.stops.map((stop) => [stop.role, stop.name, stop.visible]), [
            ["button", "Seen focus", true],
            ["link", "A link", true],
        ]);
        assert.deepEqual(keyboard.flags, []);
    });

    test("focus leaving the page before every reachable-looking control is flagged", async () => {
        const result = await renderOne("inert.html");
        assert.match(result.schemes[0].keyboard.flags.join(" "), /Focus left the page after 1 stop\(s\), but 2/);
    });

    test("a group of radio buttons is one stop, as Tab treats it, so it is not flagged", async () => {
        const result = await renderOne("radios.html");
        const keyboard = result.schemes[0].keyboard;
        assert.equal(keyboard.tabbable, 3);
        assert.deepEqual(keyboard.stops.map((stop) => stop.role), ["input radio", "input radio", "button"]);
        assert.deepEqual(keyboard.flags, []);
    });

    test("a control with no accessible name is flagged", async () => {
        const result = await renderOne("unnamed.html");
        assert.match(result.schemes[0].keyboard.flags.join(" "), /has no accessible name/);
    });

    test("console errors and failed requests are reported", async () => {
        const result = await renderOne("errors.html");
        const problems = result.schemes[0].views[0].problems.join("\n");
        assert.match(problems, /Console error: something broke/);
        assert.match(problems, /answered 404: .*missing\.json/);
    });

    test("a request the page cancels and asks again is not a finding", async () => {
        const result = await renderOne("abort-retried.html");
        assert.deepEqual(result.schemes[0].views[0].problems, []);
    });

    test("a request cancelled and never answered is a finding", async () => {
        const result = await renderOne("abort-lost.html");
        assert.match(result.schemes[0].views[0].problems.join(" "), /cancelled and never answered: .*slow\.json\?lost/);
    });

    test("findings are counted from every view", async () => {
        const result = await renderOne("errors.html");
        assert.ok(findingCount([result]) >= 2);
    });
});

describe("pictures", () => {
    test("the window grows to the page, so the picture is the page's height, not the window's", async () => {
        const result = await renderOne("tall.html");
        const view = result.schemes[0].views[0];
        assert.equal(view.height, 2000);
        assert.equal(pngHeight(view.picture), 2000);
    });

    test("200% zoom draws half the width at twice the density", async () => {
        const result = await renderOne("tall.html", { zoom: 1280, widths: [320] });
        const zoomed = result.schemes[0].views.find((view) => view.view === "zoom200");
        assert.equal(zoomed.width, 640);
        assert.equal(zoomed.scale, 2);
        assert.equal(pngHeight(zoomed.picture), 4000);
    });

    test("each scheme reaches the page by preference, storage and global", async () => {
        const result = await renderOne("scheme.html", {
            schemes: ["light", "dark"],
            schemeStorage: "colour-key",
            schemeGlobal: "colorScheme",
        });
        const seen = result.schemes.map((entry) => entry.views[0].problems.join(" "));
        assert.match(seen[0], /stored=light query=colorScheme:light prefers=light/);
        assert.match(seen[1], /stored=dark query=colorScheme:dark prefers=dark/);
    });
});

describe("failures", () => {
    // Run as a child, asynchronously, so this process's server can answer it.
    test("an address that answers 404 cannot be rendered, and the command exits 1", async () => {
        const folder = mkdtempSync(path.join(out, "fail-"));
        await assert.rejects(
            promisify(execFile)("node", [script, "--from", from, "--out", folder, "--widths", "320", "--zoom", "0", `${base}/nothing.html`]),
            (error) => error.code === 1 && /answered 404/.test(String(error.stderr)),
        );
    });

    test("a set-up module signs in once, and every view shares it", async () => {
        const setup = path.join(site, "sign-in.mjs");
        writeFileSync(setup, `export default async (page, baseUrl) => {
            await page.goto(baseUrl + "/fits.html");
            await page.context().addCookies([{ name: "session", value: "yes", url: baseUrl }]);
        };`);
        const result = await renderOne("signed-in.html", { setup });
        assert.deepEqual(result.schemes[0].views[0].problems, []);
    });

    test("a set-up module that throws stops the run", async () => {
        const setup = path.join(site, "broken.mjs");
        writeFileSync(setup, "export default async () => { throw new Error('wrong password'); };");
        await assert.rejects(renderOne("fits.html", { setup }), /Signing in with .* failed: wrong password/);
    });
});
