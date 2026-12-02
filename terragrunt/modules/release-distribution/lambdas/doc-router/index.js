'use strict';

const CRATE_REDIRECTS = [
    'regex',
    'uuid',
    'time',
    'rustc-serialize',
    'log',
    'getopts',
    'glob',
    'libc',
    'bitflags',
    'rand',
    'tempdir',
    'term',
];

const NOMICON_REDIRECTS = [
    'adv-book',
    'rustonomicon',
    'rustinomicon',
];

const PREFIXES = [
    '',
    '/stable',
    '/nightly',
];

// Generate HTTP redirect response with 301 status code and Location header.
function redirect(url) {
    const response = {
        status: '301',
        statusDescription: 'Moved Permanently',
        headers: {
            location: [{
                key: 'Location',
                value: url,
            }],
        },
    };
    return response;
}

// Generate HTTP redirect response with 302 status code and Location header
function temp_redirect(url) {
    const response = {
        status: '302',
        statusDescription: 'Found',
        headers: {
            location: [{
                key: 'Location',
                value: url,
            }],
        },
    };
    return response;
}

exports.handler = async (event) => {
    const request = event.Records[0].cf.request;
    console.log("request.uri = " + request.uri);

    // Redirect `/` to the /stable/ page
    if (request.uri === '/' || request.uri === '/index.html') {
        return temp_redirect('/stable/');
    }

    // Forward patch versioned documentation as-is.
    if (/^\/(\d+)\.(\d+)\.(\d+)\/(.*)/.test(request.uri)) {
        return request;
    }
    // Include patch version 0 if minor versioned documentation is requested
    const minor_versioned_pattern = /^\/(\d+)\.(\d+)\/(.*)/
    if (minor_versioned_pattern.test(request.uri)) {
        const patched_uri = request.uri.replace(minor_versioned_pattern, "/$1.$2.0/$3");
        return temp_redirect(patched_uri);
    }

    for (let i = 0; i < CRATE_REDIRECTS.length; i++) {
        const crate = CRATE_REDIRECTS[i];
        if (request.uri.startsWith('/' + crate)) {
            return redirect('https://docs.rs' + request.uri);
        }
    }

    for (let i = 0; i < PREFIXES.length; i++) {
        const prefix = PREFIXES[i];
        const newPrefix = prefix === '' ? '/stable' : prefix;

        // Rewrite `/trpl` to `/stable/book`
        if (request.uri.startsWith(prefix + '/trpl')) {
            const path = request.uri.slice(prefix.length + 5);
            return redirect(newPrefix + '/book' + path);
        }

        // Rewrite `/adv-book` to `/stable/nomicon`
        for (let j = 0; j < NOMICON_REDIRECTS.length; j++) {
            const name = NOMICON_REDIRECTS[j];
            if (request.uri.startsWith(prefix + '/' + name)) {
                const path = request.uri.slice(prefix.length + 1 + name.length);
                return redirect(newPrefix + '/nomicon' + path);
            }
        }
    }

    // Rewrite `/master` to `/nightly`
    if (request.uri.startsWith('/master')) {
        return redirect('/nightly' + request.uri.slice(7));
    }

    // Docs used to be under /doc, so redirect those for now
    if (request.uri.startsWith('/doc/')) {
        // Collapse repeated slashes to prevent open redirect vulnerabilities.
        // E.g. this prevents paths like `/doc//example.com` from redirecting
        // to `https://example.com`.
        const redirectTarget = request.uri.slice(4).replace(/\/+/g, '/');

        return redirect(redirectTarget);
    }

    // The `/stable`, `/beta`, and `/nightly` urls are all workable as-is
    if (request.uri.startsWith('/stable') ||
        request.uri.startsWith('/beta') ||
        request.uri.startsWith('/nightly')) {
        return request;
    }

    // Special files that are located at `/doc/$file`, they aren't published
    // with all the releases
    if (request.uri === '/favicon.ico' ||
        request.uri === '/google49c5ce1b6ff59509.html') {
        return request;
    }

    // Everything else looks under `/stable` automatically for docs
    request.uri = '/stable' + request.uri;
    return request;
};
