'use strict';

// This test intentionally loads the pinned Supabase JS CDN bundle without the
// browser-smoke stub. It verifies real package loading and client API shape;
// it does not authenticate or contact any Supabase project.
const { chromium } = require('playwright');

const CDN_URL = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.121.0';

async function main() {
  const browser = await chromium.launch({ headless: true });
  try {
    const page = await browser.newPage();
    const failures = [];
    page.on('pageerror', error => failures.push(error.message));
    await page.goto('about:blank');
    await page.addScriptTag({ url: CDN_URL, timeout: 30000 });

    const result = await page.evaluate(() => {
      const sdk = window.supabase;
      if (!sdk || typeof sdk.createClient !== 'function') {
        return { loaded: false, reason: 'window.supabase.createClient is unavailable' };
      }
      const client = sdk.createClient('https://example.supabase.co', 'public-anon-key');
      return {
        loaded: true,
        clientMethods: {
          from: typeof client.from,
          rpc: typeof client.rpc,
          authGetSession: typeof client.auth?.getSession,
          authSignIn: typeof client.auth?.signInWithPassword,
          storageFrom: typeof client.storage?.from,
          functionsInvoke: typeof client.functions?.invoke
        }
      };
    });

    if (!result.loaded) throw new Error(result.reason);
    for (const [name, type] of Object.entries(result.clientMethods)) {
      if (type !== 'function') failures.push(name + ' expected function, received ' + type);
    }
    if (failures.length) throw new Error(failures.join('; '));
    console.log('Real Supabase JS CDN runtime loaded successfully: ' + CDN_URL);
    console.log('Client API shape verified: from, rpc, auth, storage, functions.');
    console.log('No credentials or Supabase project were contacted.');
  } finally {
    await browser.close();
  }
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
