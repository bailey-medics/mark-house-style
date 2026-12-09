#!/usr/bin/env node
// Renders pages and stories in a real browser, for a review to look at and
// for screenshots. For each address it draws every width and colour scheme
// asked for, plus a 200% zoom, grows the window to the page's own height
// before each picture, and measures what can be measured rather than looked
// at: sideways overflow, console errors, failed requests and a keyboard
// pass. It writes the pictures and a report.md (and report.json) to --out.
//
// Playwright comes from the repository being rendered (--from <folder>), so
// this repository adds no dependency and each repository renders with the
// Playwright its own tests use. `just render --help` lists the flags.

import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import { pathToFileURL } from "node:url";

const USAGE = `Usage: just render --from <folder> --out <folder> [flags] <address>...

  --from <folder>        where the repository's own Playwright is installed,
                         such as its frontend folder (required)
  --out <folder>         where the pictures and report go, outside the
                         repository (required)
  --widths <list>        window widths in pixels (default 320,390,768,1440)
  --schemes <list>       colour schemes, light and dark (default light,dark)
  --scheme-storage <key> also write the scheme to localStorage under this key
                         before the page loads, as Mantine keeps it
  --scheme-global <name> also add &globals=<name>:<scheme> to the address,
                         as Storybook takes a global
  --zoom <width>         the window width shown at 200% (default 1280; 0 for none)
  --setup <file>         a module whose default export, async (page, baseUrl),
                         signs in; it runs once, and every view shares its cookies
  --wait-for <selector>  wait for this element before measuring
  --tab-limit <n>        the most Tab presses in the keyboard pass (default 60)
  --motion <reduce|full> the reduced motion setting (default reduce)
  --help                 this text

Exits 1 when an address cannot be rendered at all: the page would not load,
answered with an error status, or the set-up failed. Findings, such as
overflow or a focus that cannot be seen, are in the report and do not change
the exit code.`;

class RenderFailure extends Error {}

export function parseArguments(argv) {
    const options = {
        from: "",
        out: "",
        widths: [320, 390, 768, 1440],
        schemes: ["light", "dark"],
        schemeStorage: "",
        schemeGlobal: "",
        zoom: 1280,
        setup: "",
        waitFor: "",
        tabLimit: 60,
        motion: "reduce",
        addresses: [],
        help: false,
    };
    const valued = new Set([
        "--from", "--out", "--widths", "--schemes", "--scheme-storage",
        "--scheme-global", "--zoom", "--setup", "--wait-for", "--tab-limit",
        "--motion",
    ]);

    for (let index = 0; index < argv.length; index += 1) {
        const argument = argv[index];

        if (argument === "--help" || argument === "-h") {
            options.help = true;
            continue;
        }
        if (!argument.startsWith("--")) {
            options.addresses.push(argument);
            continue;
        }
        if (!valued.has(argument)) {
            throw new RenderFailure(`Unknown flag ${argument}. Run with --help for the list.`);
        }

        const value = argv[index + 1];
        if (value === undefined || value.startsWith("--")) {
            throw new RenderFailure(`${argument} needs a value.`);
        }
        index += 1;

        switch (argument) {
            case "--from": options.from = value; break;
            case "--out": options.out = value; break;
            case "--widths": options.widths = numberList(argument, value); break;
            case "--schemes": options.schemes = schemeList(value); break;
            case "--scheme-storage": options.schemeStorage = value; break;
            case "--scheme-global": options.schemeGlobal = value; break;
            case "--zoom": options.zoom = wholeNumber(argument, value, 0); break;
            case "--setup": options.setup = value; break;
            case "--wait-for": options.waitFor = value; break;
            case "--tab-limit": options.tabLimit = wholeNumber(argument, value, 1); break;
            case "--motion":
                if (value !== "reduce" && value !== "full") {
                    throw new RenderFailure("--motion takes reduce or full.");
                }
                options.motion = value;
                break;
        }
    }

    if (options.help) {
        return options;
    }
    if (!options.from) {
        throw new RenderFailure("--from is required: the folder where the repository's Playwright is installed.");
    }
    if (!options.out) {
        throw new RenderFailure("--out is required: a folder outside the repository for the pictures and report.");
    }
    if (options.addresses.length === 0) {
        throw new RenderFailure("Give at least one address to render.");
    }
    for (const address of options.addresses) {
        if (!/^(https?|file):/.test(address)) {
            throw new RenderFailure(`${address} is not an http, https or file address.`);
        }
    }

    return options;
}

function wholeNumber(flag, value, lowest) {
    if (!/^\d+$/.test(value) || Number(value) < lowest) {
        throw new RenderFailure(`${flag} takes a whole number of at least ${lowest}, not ${value}.`);
    }

    return Number(value);
}

function numberList(flag, value) {
    const numbers = value.split(",").map((part) => wholeNumber(flag, part.trim(), 1));

    return [...new Set(numbers)];
}

function schemeList(value) {
    const schemes = value.split(",").map((part) => part.trim());

    for (const scheme of schemes) {
        if (scheme !== "light" && scheme !== "dark") {
            throw new RenderFailure(`--schemes takes light and dark, not ${scheme}.`);
        }
    }

    return [...new Set(schemes)];
}

// The folder of the git repository holding `folder`, or "" outside one.
function repositoryOf(folder) {
    try {
        return execFileSync("git", ["-C", folder, "rev-parse", "--show-toplevel"], {
            encoding: "utf8",
            stdio: ["ignore", "pipe", "ignore"],
        }).trim();
    } catch {
        return "";
    }
}

function isInside(child, parent) {
    const relative = path.relative(parent, child);

    return relative === "" || (!relative.startsWith("..") && !path.isAbsolute(relative));
}

// --out must not sit inside the repository being rendered, nor the one the
// command was run from, so a picture is never committed by accident.
export function checkOutFolder(out, from) {
    const resolved = path.resolve(out);

    for (const repository of new Set([repositoryOf(process.cwd()), repositoryOf(from)])) {
        if (repository && isInside(resolved, repository)) {
            throw new RenderFailure(
                `--out ${resolved} is inside the repository ${repository}. Choose a folder outside it, such as the scratchpad.`,
            );
        }
    }

    return resolved;
}

export function loadPlaywright(from) {
    const folder = path.resolve(from);
    const require = createRequire(path.join(folder, "package.json"));

    for (const name of ["playwright", "@playwright/test"]) {
        try {
            return require(name);
        } catch (error) {
            if (error.code !== "MODULE_NOT_FOUND") {
                throw error;
            }
        }
    }

    throw new RenderFailure(
        `Playwright is not installed in ${folder}. Install the repository's own dependencies there; this tool never uses another copy.`,
    );
}

// The address for one scheme, with the Storybook global added when asked.
export function addressFor(address, scheme, schemeGlobal) {
    if (!schemeGlobal) {
        return address;
    }

    const separator = address.includes("?") ? "&" : "?";

    return `${address}${separator}globals=${encodeURIComponent(schemeGlobal)}:${scheme}`;
}

// A short, safe folder name for an address.
export function slugFor(address, index) {
    const url = new URL(address);
    const words = `${url.pathname} ${url.search}`
        .replace(/[^a-zA-Z0-9]+/g, "-")
        .replace(/^-+|-+$/g, "")
        .slice(0, 60);

    return `${String(index + 1).padStart(2, "0")}-${words || "root"}`;
}

const TALLEST = 16000;

async function growToPage(page, width) {
    const height = await page.evaluate(() => Math.max(
        document.documentElement.scrollHeight,
        document.body ? document.body.scrollHeight : 0,
    ));
    const grown = Math.min(Math.max(height, 1), TALLEST);

    await page.setViewportSize({ width, height: grown });
    await page.evaluate(() => new Promise((resolve) => requestAnimationFrame(() => resolve())));

    return { height, cut: height > TALLEST };
}

async function measureOverflow(page) {
    return page.evaluate(() => {
        const limit = window.innerWidth;
        const total = document.documentElement.scrollWidth;
        if (total <= limit) {
            return null;
        }

        const wide = [];
        for (const element of document.body.querySelectorAll("*")) {
            const box = element.getBoundingClientRect();
            if (box.right > limit + 1 && box.width > 0) {
                const name = element.id ? `#${element.id}` : "";
                const classes = typeof element.className === "string" && element.className.trim()
                    ? `.${element.className.trim().split(/\s+/).slice(0, 2).join(".")}`
                    : "";
                wide.push(`${element.tagName.toLowerCase()}${name}${classes} reaches ${Math.round(box.right)}px`);
            }
            if (wide.length === 5) {
                break;
            }
        }

        return { scrollWidth: total, windowWidth: limit, elements: wide };
    });
}

// Presses Tab from the top of the page and lists each stop. Focus that
// cannot be seen is judged by comparing the element's and its parent's
// outline, shadow, border and background with and without focus.
async function keyboardPass(page, limit) {
    await page.evaluate(() => {
        if (document.activeElement && document.activeElement !== document.body) {
            document.activeElement.blur();
        }
    });

    // A group of radio buttons with one name is one Tab stop: Tab lands on
    // the group once and the arrow keys move between its buttons. So each
    // named group counts once, as the browser does, or a page with a
    // three-way choice would look as if focus left it two stops early.
    const tabbable = await page.evaluate(() => {
        const selector = "a[href], button, input, select, textarea, summary, [tabindex]";
        const radioGroups = new Set();

        return [...document.querySelectorAll(selector)].filter((element) => {
            if (element.disabled || element.getAttribute("tabindex") === "-1") {
                return false;
            }
            if (element instanceof HTMLInputElement && element.type === "hidden") {
                return false;
            }
            const box = element.getBoundingClientRect();
            const style = getComputedStyle(element);
            if (box.width === 0 || box.height === 0 || style.visibility === "hidden") {
                return false;
            }

            if (element instanceof HTMLInputElement && element.type === "radio" && element.name) {
                const owner = element.form ? [...document.forms].indexOf(element.form) : -1;
                const group = `${owner} ${element.name}`;
                if (radioGroups.has(group)) {
                    return false;
                }
                radioGroups.add(group);
            }

            return true;
        }).length;
    });

    const stops = [];
    const flags = [];
    const seen = new Map();

    for (let press = 1; press <= limit; press += 1) {
        await page.keyboard.press("Tab");

        const stop = await page.evaluate(() => {
            const element = document.activeElement;
            if (!element || element === document.body || element === document.documentElement) {
                return null;
            }

            const look = (node) => {
                if (!node) {
                    return "";
                }
                const style = getComputedStyle(node);
                return [style.outlineStyle, style.outlineWidth, style.outlineColor, style.boxShadow,
                    style.borderColor, style.backgroundColor, style.textDecorationLine].join("|");
            };
            const focused = look(element) + look(element.parentElement);

            if (!element.dataset.renderStop) {
                element.dataset.renderStop = String(document.querySelectorAll("[data-render-stop]").length + 1);
            }
            const id = element.dataset.renderStop;

            element.blur();
            const unfocused = look(element) + look(element.parentElement);
            element.focus({ preventScroll: true });

            const labelled = element.getAttribute("aria-labelledby");
            const labelledText = labelled
                ? labelled.split(/\s+/).map((part) => document.getElementById(part)?.textContent ?? "").join(" ")
                : "";
            const labels = "labels" in element && element.labels
                ? [...element.labels].map((label) => label.textContent).join(" ")
                : "";
            const name = (element.getAttribute("aria-label") || labelledText || labels
                || element.getAttribute("alt") || element.getAttribute("title")
                || element.textContent || element.getAttribute("placeholder") || "")
                .replace(/\s+/g, " ").trim().slice(0, 80);
            const role = element.getAttribute("role")
                || ({ A: "link", BUTTON: "button", SELECT: "combobox", TEXTAREA: "textbox", SUMMARY: "button" })[element.tagName]
                || (element.tagName === "INPUT" ? `input ${element.type}` : element.tagName.toLowerCase());

            return { id, role, name, visible: focused !== unfocused };
        });

        if (stop === null) {
            break;
        }
        if (seen.has(stop.id)) {
            if (seen.get(stop.id) === 1 && stops.length > 1) {
                break;
            }
            flags.push(`Tab ${press} landed on ${stop.role} "${stop.name}" again, at stop ${seen.get(stop.id)} before.`);
            break;
        }

        seen.set(stop.id, stops.length + 1);
        stops.push(stop);

        if (!stop.name) {
            flags.push(`Stop ${stops.length}, a ${stop.role}, has no accessible name.`);
        }
        if (!stop.visible) {
            flags.push(`Stop ${stops.length}, ${stop.role} "${stop.name}", shows no visible focus.`);
        }
    }

    if (stops.length < tabbable && stops.length < limit) {
        flags.push(`Focus left the page after ${stops.length} stop(s), but ${tabbable} element(s) look reachable by Tab.`);
    }
    if (stops.length === limit) {
        flags.push(`The pass stopped at the limit of ${limit} Tab presses; raise --tab-limit to see the rest.`);
    }

    return { stops, flags, tabbable };
}

async function openPage(browser, options, view, storageState, scheme) {
    const context = await browser.newContext({
        viewport: { width: view.width, height: 800 },
        deviceScaleFactor: view.scale,
        colorScheme: scheme,
        reducedMotion: options.motion === "reduce" ? "reduce" : "no-preference",
        storageState,
    });

    if (options.schemeStorage) {
        await context.addInitScript(([key, value]) => {
            window.localStorage.setItem(key, value);
        }, [options.schemeStorage, scheme]);
    }

    const page = await context.newPage();
    const problems = [];
    const answered = new Set();
    const cancelled = [];

    page.on("console", (message) => {
        if (message.type() === "error") {
            problems.push(`Console error: ${message.text().slice(0, 300)}`);
        }
    });
    page.on("pageerror", (error) => problems.push(`Uncaught error: ${String(error.message).slice(0, 300)}`));
    // A page cancelling its own request, as React's strict mode does when it
    // mounts twice, is not a failure if the same address is answered later.
    // One cancelled and never answered is reported once the page settles.
    page.on("requestfailed", (request) => {
        const reason = request.failure()?.errorText ?? "no reason given";
        if (reason.includes("ERR_ABORTED")) {
            cancelled.push(request.url());
            return;
        }
        problems.push(`Request failed: ${request.url()} (${reason})`);
    });
    page.on("response", (response) => {
        answered.add(response.url());
        if (response.status() >= 400) {
            problems.push(`Request answered ${response.status()}: ${response.url()}`);
        }
    });

    const allProblems = () => [
        ...problems,
        ...cancelled.filter((url) => !answered.has(url)).map((url) => `Request cancelled and never answered: ${url}`),
    ];

    return { context, page, allProblems };
}

async function loadAddress(page, address, waitFor) {
    let response;

    try {
        response = await page.goto(address, { waitUntil: "load", timeout: 30000 });
    } catch (error) {
        throw new RenderFailure(`${address} would not load: ${error.message.split("\n")[0]}`);
    }
    if (response && response.status() >= 400) {
        throw new RenderFailure(`${address} answered ${response.status()}.`);
    }

    const notes = [];
    try {
        await page.waitForLoadState("networkidle", { timeout: 10000 });
    } catch {
        notes.push("The network never went quiet for half a second, so the page may still have been loading.");
    }
    if (waitFor) {
        try {
            await page.waitForSelector(waitFor, { timeout: 15000 });
        } catch {
            throw new RenderFailure(`${address} never showed ${waitFor}.`);
        }
    }

    return notes;
}

async function signIn(browser, options) {
    if (!options.setup) {
        return undefined;
    }

    const module = await import(pathToFileURL(path.resolve(options.setup)).href);
    if (typeof module.default !== "function") {
        throw new RenderFailure(`${options.setup} has no default export to sign in with.`);
    }

    const context = await browser.newContext();
    const page = await context.newPage();
    const baseUrl = new URL(options.addresses[0]).origin;

    try {
        await module.default(page, baseUrl);
    } catch (error) {
        throw new RenderFailure(`Signing in with ${options.setup} failed: ${error.message.split("\n")[0]}`);
    }

    const state = await context.storageState();
    await context.close();

    return state;
}

function viewsFor(options) {
    const views = options.widths.map((width) => ({ name: `${width}`, width, scale: 1 }));

    if (options.zoom > 0) {
        views.push({ name: "zoom200", width: Math.round(options.zoom / 2), scale: 2, zoomOf: options.zoom });
    }

    return views;
}

async function renderAddress(browser, options, storageState, address, index, outFolder) {
    const folder = path.join(outFolder, slugFor(address, index));
    const result = { address, folder, schemes: [] };
    const views = viewsFor(options);
    const widest = Math.max(...options.widths);

    mkdirSync(folder, { recursive: true });

    for (const scheme of options.schemes) {
        const schemed = addressFor(address, scheme, options.schemeGlobal);
        const entry = { scheme, address: schemed, views: [], keyboard: null };

        for (const view of views) {
            const { context, page, allProblems } = await openPage(browser, options, view, storageState, scheme);

            try {
                const notes = await loadAddress(page, schemed, options.waitFor);
                const overflow = await measureOverflow(page);
                const grown = await growToPage(page, view.width);
                const picture = path.join(folder, `${scheme}-${view.name}.png`);

                await page.screenshot({ path: picture });

                // After the picture, so it never shows a focused control.
                const keyboard = view.scale === 1 && view.width === widest
                    ? await keyboardPass(page, options.tabLimit)
                    : null;

                if (grown.cut) {
                    notes.push(`The page is ${grown.height}px tall; the picture stops at ${TALLEST}px.`);
                }
                if (keyboard) {
                    entry.keyboard = keyboard;
                }
                entry.views.push({
                    view: view.name,
                    width: view.width,
                    scale: view.scale,
                    picture,
                    height: grown.height,
                    overflow,
                    problems: [...new Set(allProblems())],
                    notes,
                });
            } finally {
                await context.close();
            }
        }

        result.schemes.push(entry);
    }

    return result;
}

export function findingCount(results) {
    let count = 0;

    for (const result of results) {
        for (const entry of result.schemes) {
            for (const view of entry.views) {
                count += (view.overflow ? 1 : 0) + view.problems.length;
            }
            count += entry.keyboard ? entry.keyboard.flags.length : 0;
        }
    }

    return count;
}

export function reportMarkdown(results, options) {
    const lines = [
        "# Render report",
        "",
        `Widths ${options.widths.join(", ")}${options.zoom > 0 ? `, and ${options.zoom} at 200% zoom` : ""}; `
            + `schemes ${options.schemes.join(" and ")}; motion ${options.motion}.`,
        "",
        "These are measurements for a review to read, not a verdict. Look at the pictures too.",
    ];

    for (const result of results) {
        lines.push("", `## ${result.address}`, "", `Pictures in \`${result.folder}\`.`);

        for (const entry of result.schemes) {
            lines.push("", `### ${entry.scheme}`);

            for (const view of entry.views) {
                const label = view.view === "zoom200" ? `${view.width * 2} at 200% zoom` : `${view.width} wide`;
                const findings = [];

                if (view.overflow) {
                    findings.push(`Sideways overflow: the page is ${view.overflow.scrollWidth}px wide in a ${view.overflow.windowWidth}px window.`);
                    for (const element of view.overflow.elements) {
                        findings.push(`  ${element}`);
                    }
                }
                findings.push(...view.problems, ...view.notes);

                lines.push("", `- **${label}** - \`${path.basename(view.picture)}\`, ${view.height}px tall.`);
                for (const finding of findings) {
                    lines.push(`  - ${finding}`);
                }
            }

            if (entry.keyboard) {
                const { stops, flags, tabbable } = entry.keyboard;
                lines.push("", `Keyboard pass at ${Math.max(...options.widths)} wide: ${stops.length} stop(s), ${tabbable} element(s) look reachable.`);
                for (const flag of flags) {
                    lines.push(`- ${flag}`);
                }
                stops.forEach((stop, index) => {
                    lines.push(`  ${index + 1}. ${stop.role} "${stop.name}"${stop.visible ? "" : " (no visible focus)"}`);
                });
            }
        }
    }

    return `${lines.join("\n")}\n`;
}

export async function render(options) {
    const outFolder = checkOutFolder(options.out, options.from);
    const playwright = loadPlaywright(options.from);
    let browser;

    mkdirSync(outFolder, { recursive: true });

    try {
        browser = await playwright.chromium.launch();
    } catch (error) {
        throw new RenderFailure(`Chromium would not start: ${error.message.split("\n")[0]}`);
    }

    try {
        const storageState = await signIn(browser, options);
        const results = [];

        for (const [index, address] of options.addresses.entries()) {
            results.push(await renderAddress(browser, options, storageState, address, index, outFolder));
        }

        writeFileSync(path.join(outFolder, "report.json"), `${JSON.stringify(results, null, 2)}\n`);
        writeFileSync(path.join(outFolder, "report.md"), reportMarkdown(results, options));

        return { outFolder, results };
    } finally {
        await browser.close();
    }
}

async function main() {
    try {
        const options = parseArguments(process.argv.slice(2));

        if (options.help) {
            console.log(USAGE);
            return;
        }

        const { outFolder, results } = await render(options);
        const findings = findingCount(results);

        console.log(`  Rendered ${results.length} address(es) into ${outFolder}.`);
        console.log(`  ${findings} finding(s); read ${path.join(outFolder, "report.md")}.`);
    } catch (error) {
        if (error instanceof RenderFailure) {
            console.error(`✗ ${error.message}`);
            process.exit(1);
        }
        throw error;
    }
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
    await main();
}
