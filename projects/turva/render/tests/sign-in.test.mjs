// Tests for how the Turva render sign-in finds the demo account. They need
// no browser: signing in for real is tried against a running stack.

import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { after, test } from "node:test";

import { demoAccount, demoEmail, demoPassword, turvaCheckout } from "../sign-in.mjs";

const DEFINITION = `title: Demo
authors:
  digital_lead:
    name: Someone Else
    email: lead@example.org
  cso:
    name: Dr Anita Patel
    email: a.patel@riverbank.example.nhs.uk
values:
  organisation: Riverbank
`;
const SEED = `DEMO_SLUG = "demo-bp-at-home"\nDEFAULT_PASSWORD = "from-the-command"  # nosec B105\n`;

const made = [];

function checkout({ env = "" } = {}) {
    const folder = mkdtempSync(path.join(tmpdir(), "turva-checkout-"));
    made.push(folder);
    mkdirSync(path.join(folder, "demo"));
    mkdirSync(path.join(folder, "app", "safetyfiles", "management", "commands"), { recursive: true });
    writeFileSync(path.join(folder, "demo", "riverbank-bp-at-home.yaml"), DEFINITION);
    writeFileSync(path.join(folder, "app", "safetyfiles", "management", "commands", "seed_demo.py"), SEED);
    if (env) {
        writeFileSync(path.join(folder, ".env"), env);
    }

    return folder;
}

after(() => {
    for (const folder of made) {
        rmSync(folder, { recursive: true, force: true });
    }
});

test("the email is the CSO's, not another author's", () => {
    assert.equal(demoEmail(DEFINITION), "a.patel@riverbank.example.nhs.uk");
});

test("a definition with no CSO email fails, saying so", () => {
    assert.throws(() => demoEmail("authors:\n  digital_lead:\n    email: x@y\n"), /No email under authors: cso:/);
});

test("the password comes from the environment first", () => {
    assert.equal(demoPassword(SEED, "TURVA_DEMO_PASSWORD=from-env-file\n", { TURVA_DEMO_PASSWORD: "from-environment" }), "from-environment");
});

test("then from the checkout's .env", () => {
    assert.equal(demoPassword(SEED, "OTHER=1\nTURVA_DEMO_PASSWORD=\"from-env-file\"\n", {}), "from-env-file");
});

test("then the seeding command's default", () => {
    assert.equal(demoPassword(SEED, "", {}), "from-the-command");
});

test("with none of them, it fails rather than guessing", () => {
    assert.throws(() => demoPassword("DEMO_SLUG = 1\n", "", {}), /No DEFAULT_PASSWORD/);
});

test("the account is read from the checkout's own files", () => {
    assert.deepEqual(demoAccount(checkout({ env: "TURVA_DEMO_PASSWORD=local\n" }), {}), {
        email: "a.patel@riverbank.example.nhs.uk",
        password: "local",
    });
});

test("a checkout without the demo definition fails, naming the file", () => {
    const folder = checkout();
    rmSync(path.join(folder, "demo"), { recursive: true });
    assert.throws(() => demoAccount(folder, {}), /riverbank-bp-at-home\.yaml is missing/);
});

test("TURVA_CHECKOUT names the checkout", () => {
    assert.equal(turvaCheckout({ TURVA_CHECKOUT: "/some/turva" }), "/some/turva");
});

test("outside a checkout, it says to set TURVA_CHECKOUT", () => {
    assert.throws(() => turvaCheckout({}, tmpdir()), /set TURVA_CHECKOUT/);
});
