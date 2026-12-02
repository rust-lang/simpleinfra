// A test that asserts that the redirects work correctly.
// It can be run with
// node --test test.mjs

import { test } from "node:test";
import assert from "node:assert";
import lambda from "./index.js";

async function invokeHandler(uri) {
  // Invoke the lambda handler with an event containing the request URI
  return await lambda.handler({
    Records: [
      {
        cf: {
          request: {
            uri,
          },
        },
      },
    ],
  });
}

test("example expected redirects", async (t) => {
  const redirects = [
    // root
    { from: "/", to: "/stable/" },
    { from: "/index.html", to: "/stable/" },
    // minor versions get patch version 0
    { from: "/1.2/std/", to: "/1.2.0/std/" },
    // crate redirects
    { from: "/regex", to: "https://docs.rs/regex" },
    { from: "/log", to: "https://docs.rs/log" },
    { from: "/rand/0.9.1/rand/", to: "https://docs.rs/rand/0.9.1/rand/" },
    // trpl
    { from: "/trpl", to: "/stable/book" },
    { from: "/stable/trpl/hello", to: "/stable/book/hello" },
    { from: "/nightly/trpl", to: "/nightly/book" },
    // adv-book
    { from: "/adv-book", to: "/stable/nomicon" },
    { from: "/stable/adv-book/hello", to: "/stable/nomicon/hello" },
    { from: "/nightly/adv-book", to: "/nightly/nomicon" },
    // master
    { from: "/master/hello", to: "/nightly/hello" },
    // /doc
    { from: "/doc/std", to: "/std" },
    { from: "/doc/hello", to: "/hello" },
    // Test that repeated slashes are collapsed to prevent open redirect vulnerabilities
    { from: "/doc//example.com/something", to: "/example.com/something" },
  ];

  for (const redir of redirects) {
    await t.test(`redirect ${redir.from}`, async (t) => {
      const response = await invokeHandler(redir.from);

      assert(["301", "302"].includes(response.status));

      const location = response.headers.location[0];
      assert.strictEqual(location.key, "Location");

      assert.strictEqual(location.value, redir.to);
    });
  }
});

test("ensure the default rewrite to /stable", async (t) => {
  const request = await invokeHandler("/std");
  assert.strictEqual(request.uri, "/stable/std");
});

test("ensure no infinite redirect for /doc[^/]", async (t) => {
  const request = await invokeHandler("/docs/std");
  assert.strictEqual(request.uri, "/stable/docs/std");
});

test("pass through requests that need no rewrite", async (t) => {
  const uris = [
    // patch versioned docs
    "/1.2.3/std/",
    // channels
    "/stable/std/",
    "/beta/",
    "/nightly/std/",
    // special files
    "/favicon.ico",
    "/google49c5ce1b6ff59509.html",
  ];

  for (const uri of uris) {
    await t.test(`pass through ${uri}`, async (t) => {
      assert.deepStrictEqual(await invokeHandler(uri), { uri });
    });
  }
});
