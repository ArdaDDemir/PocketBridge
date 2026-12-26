#!/usr/bin/env node
// Takes pictures of the website in headless Chrome, to check its layout in several window sizes, languages and
// appearances. Also prints what went wrong on a page: HTTP errors, files that did not load, JavaScript exceptions.
//
//   python3 -m http.server 8765 --bind 127.0.0.1 --directory site/public     # first: serve the website
//   node tools/site_capture.mjs jobs.json [filter]                           # filter: only jobs with this in the name
//
// jobs.json is a list of jobs like this one:
//   {"name": "en-desktop", "url": "http://127.0.0.1:8765/", "out": "/tmp/pb/en.png",
//    "width": 1440, "height": 1600, "dark": true, "seg": 1600}
//
//   name                  appears in the output; the filter looks for it
//   url, out              address of the page, and path of the pictures
//   width, height, dpr    size of the window, and pixels per point (default: 1440, 900, 1)
//   mobile                behave like a phone with a touch screen (default: false)
//   dark                  prefers-color-scheme: dark (default: false)
//   wait                  milliseconds to wait after the page has loaded (default: 700)
//   scroll                scroll through the page once, because some pictures only load then (default: true)
//   open                  open all <details> (default: false)
//   at                    scroll to this element, a selector such as "#download"
//
// These decide which pictures are taken after that:
//   fold                  what the window shows: <out>-fold.png (default: true)
//   seg                   the whole page, one picture every so many points: <out>-00.png, <out>-01.png, ...
//
// Needs Google Chrome, and Node 22 or later for its built-in WebSocket. Chrome runs with a profile of its own in /tmp
// and never touches yours.
import { spawn } from "node:child_process";
import fs from "node:fs";
import path from "node:path";

const CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const PORT = 9333;
const PROFILE = "/tmp/pocketbridge-chrome-profile";
const SPACE_ABOVE_ELEMENT = 70; // the menu bar stays at the top of the window and would cover the element

const sleep = (milliseconds) => new Promise((resolve) => setTimeout(resolve, milliseconds));

async function main() {
  if (!process.argv[2]) {
    console.error("Usage: node tools/site_capture.mjs jobs.json [filter]");
    process.exit(2);
  }
  if (!fs.existsSync(CHROME)) {
    console.error(`== STOP: ${CHROME} is missing. Install Google Chrome.`);
    process.exit(1);
  }
  const jobs = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
  const filter = process.argv[3] || "";
  const chrome = startChrome();
  // Also after Ctrl-C: the next run would talk to this old Chrome.
  for (const signal of ["SIGINT", "SIGTERM", "SIGHUP"]) {
    process.on(signal, () => {
      chrome.kill();
      process.exit(130);
    });
  }
  try {
    const page = await connectToPage();
    for (const job of jobs) {
      if (filter && !job.name.includes(filter)) continue;
      await capture(page, job);
    }
    page.close();
  } finally {
    chrome.kill(); // also after an error: the next run would talk to this old Chrome
  }
}

// Chrome and the DevTools protocol

function startChrome() {
  return spawn(CHROME, [
    "--headless=new", `--remote-debugging-port=${PORT}`, `--user-data-dir=${PROFILE}`,
    "--no-first-run", "--no-default-browser-check", "--hide-scrollbars", "--disable-extensions",
    "--force-color-profile=srgb", "about:blank",
  ], { stdio: "ignore" });
}

async function connectToPage() {
  await waitUntilChromeAnswers();
  const targets = await (await fetch(`http://127.0.0.1:${PORT}/json/list`)).json();
  const page = await connect(targets.find((target) => target.type === "page").webSocketDebuggerUrl);
  await page.send("Page.enable");
  await page.send("Runtime.enable");
  await page.send("Network.enable");
  // style.css and other files keep their address when they change; an old copy must not be used.
  await page.send("Network.setCacheDisabled", { cacheDisabled: true });
  return page;
}

async function waitUntilChromeAnswers() {
  for (let attempt = 0; attempt < 150; attempt++) {
    try {
      const answer = await fetch(`http://127.0.0.1:${PORT}/json/version`);
      if (answer.ok) return;
    } catch { /* it is still starting */ }
    await sleep(100);
  }
  throw new Error("Chrome did not start");
}

/** A connection to one page. `send` calls a method and waits for its result, `on` and `off` are for events. */
function connect(url) {
  return new Promise((resolve, reject) => {
    const socket = new WebSocket(url);
    const unanswered = new Map(); // calls by their id
    const listeners = new Set();
    let lastId = 0;
    socket.onopen = () => resolve({
      send(method, params = {}) {
        return new Promise((resolveCall, rejectCall) => {
          const id = ++lastId;
          unanswered.set(id, { resolveCall, rejectCall });
          socket.send(JSON.stringify({ id, method, params }));
        });
      },
      on(listener) { listeners.add(listener); },
      off(listener) { listeners.delete(listener); },
      close() { socket.close(); },
    });
    socket.onmessage = (event) => {
      const message = JSON.parse(event.data);
      if (message.id && unanswered.has(message.id)) {
        const { resolveCall, rejectCall } = unanswered.get(message.id);
        unanswered.delete(message.id);
        if (message.error) rejectCall(new Error(message.error.message)); else resolveCall(message.result);
      } else if (message.method) {
        for (const listener of listeners) listener(message);
      }
    };
    socket.onerror = () => reject(new Error("WebSocket error"));
  });
}

// One job

async function capture(page, job) {
  const { width = 1440, height = 900, dpr = 1, mobile = false, dark = false } = job;
  const { scroll = true, fold = true, seg = 0 } = job;
  fs.mkdirSync(path.dirname(job.out), { recursive: true });
  const outWithoutEnding = job.out.replace(/\.png$/, "");
  const problems = [];
  const noteProblem = (message) => {
    const problem = problemIn(message);
    if (problem) problems.push(problem);
  };
  page.on(noteProblem);

  await emulateDevice(page, { width, height, dpr, mobile, dark });
  await openAddress(page, job.url);
  await sleep(job.wait ?? 700);
  if (job.open) await openDetails(page); // first: it makes the page higher
  const pageHeight = await evaluate(page, "document.documentElement.scrollHeight");
  // With smooth scrolling, a picture would be taken while the page still moves.
  await evaluate(page, "document.documentElement.style.scrollBehavior = 'auto'");
  if (scroll) await scrollThrough(page, pageHeight, height);
  if (job.at) await scrollToElement(page, job.at);

  let pictures = 0;
  if (fold) {
    await takePicture(page, `${outWithoutEnding}-fold.png`);
    pictures += 1;
  }
  if (seg) pictures += await takeWholePage(page, outWithoutEnding, { pageHeight, windowHeight: height, step: seg });

  page.off(noteProblem);
  const problemList = problems.length ? `\n  PROBLEMS:\n  ${problems.join("\n  ")}` : "";
  console.log(`${job.name}: height ${pageHeight}, ${pictures} pictures${problemList}`);
}

/** What an event says about a problem on the page, or undefined for any other event. */
function problemIn({ method, params }) {
  if (method === "Network.responseReceived" && params.response.status >= 400) {
    return `HTTP ${params.response.status} ${params.response.url}`;
  }
  if (method === "Network.loadingFailed" && !params.canceled && params.type !== "Other") {
    return `FAILED ${params.errorText} ${params.requestId}`;
  }
  if (method === "Runtime.exceptionThrown") {
    return `JavaScript exception: ${params.exceptionDetails.text}`;
  }
}

async function emulateDevice(page, { width, height, dpr, mobile, dark }) {
  await page.send("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: dpr, mobile });
  await page.send("Emulation.setTouchEmulationEnabled", { enabled: mobile });
  await page.send("Emulation.setEmulatedMedia", {
    features: [{ name: "prefers-color-scheme", value: dark ? "dark" : "light" }],
  });
}

/** Opens a page and waits until it and its fonts have loaded. */
async function openAddress(page, url) {
  const loaded = new Promise((resolve) => {
    page.on(function onLoad({ method }) {
      if (method !== "Page.loadEventFired") return;
      page.off(onLoad);
      resolve();
    });
  });
  await page.send("Page.navigate", { url });
  await loaded;
  await page.send("Runtime.evaluate", { expression: "document.fonts.ready.then(() => true)", awaitPromise: true });
}

async function evaluate(page, expression) {
  return (await page.send("Runtime.evaluate", { expression, returnByValue: true })).result.value;
}

/** Down and back up again, so that late pictures are loaded and animations that scrolling starts are over. */
async function scrollThrough(page, pageHeight, windowHeight) {
  for (let top = 0; top < pageHeight; top += Math.round(windowHeight * 0.7)) {
    await evaluate(page, `window.scrollTo(0, ${top})`);
    await sleep(220);
  }
  await evaluate(page, "window.scrollTo(0, 0)");
  await sleep(700);
}

async function openDetails(page) {
  await evaluate(page, "document.querySelectorAll('details').forEach((details) => { details.open = true; })");
  await sleep(300);
}

async function scrollToElement(page, selector) {
  const element = `document.querySelector(${JSON.stringify(selector)})`;
  const isThere = await evaluate(page, `${element} !== null`); // undefined when the selector is not valid
  if (!isThere) throw new Error(`"at": no element of the page matches ${selector}`);
  const top = `${element}.getBoundingClientRect().top`;
  await evaluate(page, `window.scrollTo(0, ${top} + window.scrollY - ${SPACE_ABOVE_ELEMENT})`);
  await sleep(500);
}

async function takePicture(page, file) {
  const { data } = await page.send("Page.captureScreenshot", { format: "png" });
  fs.writeFileSync(file, Buffer.from(data, "base64"));
}

/** One picture every `step` points down to the end of the page. Returns how many it took. */
async function takeWholePage(page, outWithoutEnding, { pageHeight, windowHeight, step }) {
  const lastTop = Math.max(0, pageHeight - windowHeight);
  for (let index = 0; ; index++) {
    const top = Math.min(index * step, lastTop);
    await evaluate(page, `window.scrollTo(0, ${top})`);
    await sleep(350);
    await takePicture(page, `${outWithoutEnding}-${String(index).padStart(2, "0")}.png`);
    if (top === lastTop) return index + 1;
  }
}

await main();
