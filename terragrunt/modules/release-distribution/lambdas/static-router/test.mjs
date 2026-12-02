// A test that asserts that the rewrites and redirects work correctly.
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

test("rewrite dated /dist directories to /list-files.html", async (t) => {
  const uris = [
    "/dist/2024-01-01/",
    "/dist/2024-01-01",
    "/dist/2024-01-01/index.html",
  ];

  for (const uri of uris) {
    await t.test(`rewrite ${uri}`, async (t) => {
      const request = await invokeHandler(uri);
      assert.deepStrictEqual(request, { uri: "/list-files.html" });
    });
  }
});

test("redirect /rustup.sh to https://sh.rustup.rs", async (t) => {
  const response = await invokeHandler("/rustup.sh");

  assert.strictEqual(response.status, "301");
  assert.strictEqual(response.statusDescription, "Moved Permanently");

  const location = response.headers.location[0];
  assert.strictEqual(location.key, "Location");
  assert.strictEqual(location.value, "https://sh.rustup.rs");

  assert.match(
    response.body,
    /^echo " {4}curl https:\/\/sh\.rustup\.rs -sSf \| sh"$/m
  );
});

test("redirect /doc/master to doc.rust-lang.org/stable", async (t) => {
  const response = await invokeHandler("/doc/master/std/index.html");

  assert.strictEqual(response.status, "301");
  assert.strictEqual(response.statusDescription, "Moved Permanently");

  const location = response.headers.location[0];
  assert.strictEqual(location.key, "Location");
  assert.strictEqual(
    location.value,
    "https://doc.rust-lang.org/stable/std/index.html"
  );

  assert.strictEqual(
    response.body,
    "The documentation now lives under doc.rust-lang.org"
  );
});

test("pass through other requests unchanged", async (t) => {
  const uris = [
    "/dist/channel-rust-stable.toml",
    "/dist/2024-01-01/channel-rust-stable.toml",
  ];

  for (const uri of uris) {
    await t.test(`pass through ${uri}`, async (t) => {
      const request = await invokeHandler(uri);
      assert.deepStrictEqual(request, { uri });
    });
  }
});
