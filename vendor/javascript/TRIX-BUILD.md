# trix-dompurify.js

`trix-dompurify.js` here is Trix 2.1.19's ES module build (`dist/trix.esm.js`, the same file npm's `trix@2.1.19` ships) rebuilt with DOMPurify 3.5.0 inlined instead of 3.4.2. DOMPurify 3.4.12 through 3.4.17 fixed advisories that apply when HTML is pasted or loaded into the editor, and no Trix release bundles a fixed DOMPurify yet. Trix declares `dompurify ^3.2.5`, so 3.5.0 is within its own range.

`config/importmap.rb` pins `trix` to `trix-dompurify.js`. It has its own name because the `action_text-trix` gem also ships a `trix.js`, and which of two same-named assets is served depends on the order of the asset paths, which differs between machines. The stylesheet still comes from the gem (it's identical to npm's `trix@2.1.19` `dist/trix.css`).

## Build

Node 18 or later and Yarn 1. Run from an empty scratch directory (for example `tmp/trix-build`), not the app:

```sh
npm pack trix@2.1.19 dompurify@3.5.0
curl -sSL -o trix-src.tar.gz https://github.com/basecamp/trix/archive/refs/tags/v2.1.19.tar.gz
tar xzf trix-src.tar.gz
mkdir npm && tar xzf trix-2.1.19.tgz -C npm
cd trix-2.1.19
PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 yarn install --frozen-lockfile --ignore-scripts
yarn rollup -c
cmp ../npm/package/dist/trix.esm.js dist/trix.esm.js   # Trix's own build reproduces npm's file
rm -rf node_modules/dompurify && mkdir node_modules/dompurify
tar xzf ../dompurify-3.5.0.tgz -C node_modules/dompurify --strip-components=1
yarn rollup -c
cp dist/trix.esm.js <app>/vendor/javascript/trix-dompurify.js
```

This is Trix's own `build-js` step (`rollup -c` with its `rollup.config.js` and `yarn.lock`), with only `node_modules/dompurify` replaced. Swapping the package keeps Trix's `package.json`, which the bundle inlines, unchanged. Compared with npm's `dist/trix.esm.js`, the result differs only in the DOMPurify section and in the bundle's name for the DOMPurify instance (`purify` becomes `purify_default`). It has one `@license DOMPurify 3.5.0` header and no other DOMPurify copy.

Checksums of this build:

- `trix-2.1.19.tgz` sha256 `9682d897ee94afc6a9fd463c85e6ec1b69c608890c4f366311f5b9562a5dbd5c`
- `dompurify-3.5.0.tgz` sha256 `faa5f2bfe2814384b83d6edb4ed66812fbfdb2a654b4d59edd4b12304058ec20`
- `trix-dompurify.js` sha256 `4e39d34b195ead475fc4ccde72e0a43b98a5169844c8cf30302b5ad4d3893d2e`

`test/integration/trix_asset_test.rb` checks the served file carries DOMPurify 3.5.0 and no 3.4.2.

## Remove

Once an `action_text-trix` release bundles DOMPurify 3.4.17 or later, delete `trix-dompurify.js` and this file, set the pin back to `pin "trix"`, and update the version the asset test expects (or drop that test).
