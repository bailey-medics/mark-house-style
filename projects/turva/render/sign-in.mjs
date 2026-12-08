// Signs `just render` in to a Turva checkout's own stack, as the demo
// account `./s/seed-demo` creates. Pass it with
// `--setup ~/github/mark-house-style/projects/turva/render/sign-in.mjs`.
//
// The account is read from the checkout at run time, never written down
// here: the email is the demo safety file's Clinical Safety Officer in
// demo/riverbank-bp-at-home.yaml, and the password is TURVA_DEMO_PASSWORD,
// from the environment or the checkout's .env, or else DEFAULT_PASSWORD in
// app/safetyfiles/management/commands/seed_demo.py. The checkout is
// TURVA_CHECKOUT when set, otherwise the repository `just render` runs in.

import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import path from "node:path";

const DEFINITION = path.join("demo", "riverbank-bp-at-home.yaml");
const SEED_COMMAND = path.join("app", "safetyfiles", "management", "commands", "seed_demo.py");

export function turvaCheckout(environment = process.env, cwd = process.cwd()) {
    if (environment.TURVA_CHECKOUT) {
        return path.resolve(environment.TURVA_CHECKOUT);
    }

    try {
        return execFileSync("git", ["-C", cwd, "rev-parse", "--show-toplevel"], {
            encoding: "utf8",
            stdio: ["ignore", "pipe", "ignore"],
        }).trim();
    } catch {
        throw new Error(`${cwd} is not in a Turva checkout; set TURVA_CHECKOUT.`);
    }
}

function readIn(checkout, file) {
    const full = path.join(checkout, file);

    if (!existsSync(full)) {
        throw new Error(`${full} is missing, so the demo account cannot be read.`);
    }

    return readFileSync(full, "utf8");
}

// The email under authors: cso: in the demo definition.
export function demoEmail(definition) {
    const match = definition.match(/^authors:\s*\n(?:[ \t]+.*\n)*?[ \t]+cso:\s*\n(?:[ \t]+.*\n)*?[ \t]+email:\s*["']?([^"'\s]+)["']?/m);

    if (!match) {
        throw new Error(`No email under authors: cso: in ${DEFINITION}.`);
    }

    return match[1];
}

export function demoPassword(seedCommand, dotEnv, environment = process.env) {
    if (environment.TURVA_DEMO_PASSWORD) {
        return environment.TURVA_DEMO_PASSWORD;
    }

    const fromEnvFile = dotEnv.match(/^\s*TURVA_DEMO_PASSWORD\s*=\s*["']?([^"'\n]*?)["']?\s*$/m);
    if (fromEnvFile && fromEnvFile[1]) {
        return fromEnvFile[1];
    }

    const fallback = seedCommand.match(/^DEFAULT_PASSWORD\s*=\s*["']([^"']+)["']/m);
    if (!fallback) {
        throw new Error(`No DEFAULT_PASSWORD in ${SEED_COMMAND}, and TURVA_DEMO_PASSWORD is not set.`);
    }

    return fallback[1];
}

export function demoAccount(checkout, environment = process.env) {
    const envFile = path.join(checkout, ".env");
    const dotEnv = existsSync(envFile) ? readFileSync(envFile, "utf8") : "";

    return {
        email: demoEmail(readIn(checkout, DEFINITION)),
        password: demoPassword(readIn(checkout, SEED_COMMAND), dotEnv, environment),
    };
}

export default async function signIn(page, baseUrl) {
    const { email, password } = demoAccount(turvaCheckout());

    await page.goto(`${baseUrl}/login`);
    await page.getByLabel("Email address").fill(email);
    await page.getByLabel("Password", { exact: true }).fill(password);
    await page.getByRole("button", { name: "Sign in" }).click();

    try {
        await page.waitForURL(/\/safety-files/, { timeout: 15000 });
    } catch {
        throw new Error(`Signing in as ${email} did not reach /safety-files. Has ./s/seed-demo run against this stack?`);
    }
}
