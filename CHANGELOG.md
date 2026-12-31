# Changelog

## Unreleased

- fix: A wrong option or an `iconify` call with no icon no longer makes Quarto 2 end with an error. Both versions of Quarto now show a warning and write the page. (#133)

## 4.4.1 (2026-12-31)

- fix: Stop asking the Iconify API for icons, in Typst output and with `embed`, once it refuses a request because of its limit (HTTP 429). One warning gives the time to wait before the next render. (#130)
- fix: Draw Typst icons that follow the text colour on Quarto 1.5 and 1.6, where the render stopped with an error. (#131)

## 4.4.0 (2026-12-31)

- feat: Add the `embed` option, which puts the SVG of each icon in the HTML page during the render, so that visitors send no request to the Iconify API. The default does not change. (#128)
- fix: Put each preload file in the page as data, so its text can no longer run as a script, and leave out a file that is not valid JSON with a warning. (#127)
- fix: Show preloaded icons without a request to the Iconify API, because the icon component did not see the preload data. (#127)

## 4.3.4 (2026-12-30)

- fix: Keep your own SVG files in the Typst cache folder, because the cleanup now removes only the files that the extension wrote. (#124)
- fix: Try a failed icon download once for each render, with one warning for each icon, and give `curl` a time limit. (#124)

## 4.3.3 (2026-12-23)

- fix: Remove a symbolic link from the release archive, because some installers refuse an archive that holds one.

## 4.3.2 (2026-12-23)

- fix: A call that writes nothing, such as one in Word or one whose icon cannot be fetched for Typst, no longer shows `?lua-shortcode` on Quarto 2.

## 4.3.1 (2026-12-21)

- fix: Draw icons in Typst output in the colour of the surrounding text, so they show on a dark page and in links and headings. An explicit `color` still wins.

## 4.3.0 (2026-12-02)

- feat: Add the `enabled` option to turn the extension off on a page.

## 4.2.3 (2026-11-28)

- fix: Find the project folder in Quarto 2 too, so the Typst SVG cache is written to and cleaned from the project folder. (#106)

## 4.2.2 (2026-09-23)

### Documentation

- docs: Add a page for the HTML rendering modes and a page for the Typst output and its SVG cache, linked from the examples overview. (#101)

### Bug Fixes

- fix: Gate the options check at both shortcode call sites on the html:js and typst formats so non-acting formats stay silent. (#98)
- fix: Report a key nested inside an option as a warning rather than an error, so one nested typo does not invalidate the whole configuration. This matches how the extension already reports an unknown key at the top of its own block. (#98)
- fix: Refuse an icon set name or an icon name that is not a single path segment in Typst output. Such a name wrote the cached file outside the cache directory, and it now renders the `fallback` instead, as an icon the Iconify API does not hold already did. (#100)
- fix: Read the icon colour from the `color` declaration of a `style` attribute only. A property whose name ends the same way, such as `background-color`, painted the icon its value in Typst output. A declaration with an empty value no longer clears a valid earlier one, and an `!important` marker is stripped rather than sent as part of the colour. (#99)

### Refactoring

- build: Update the vendored Lua modules to 2.3.0, which includes the `schema-check` fix for an extension whose entry points are in a subdirectory. A module no longer carries a version line in its header, so its checksum changes only when its code changes. (#96)
- build: Fetch the schema validator from a Quarto Wizard release asset rather than a raw path inside its repository, which a refactor could move without notice. The vendored file is unchanged. (#97)
- build: Update the vendored Lua modules to 2.5.0, which adds the accessors that read what the schema resolves an option, an element's attributes and a format's options to. The schema validator moves to its own release train and is pinned at `schema-v2.2.0`, which accepts only `true` and `false` as a boolean. (#98)

## 4.2.1 (2026-09-07)

### Documentation

- docs: Serve the extension's social card as the Open Graph image, so a shared link shows the card rather than the first image on the page. (#93)

### Refactoring

- refactor: Take the runtime schema check from the shared `schema-check.lua` module instead of the copy written in this extension. The check reports the same faults as before. (#91)

## 4.2.0 (2026-09-06)

### New Features

- feat: Add `color` as a document option, so a Typst icon colour can be set for the whole document rather than on each shortcode.
- feat: Check the document configuration and each shortcode call against `_schema.yml`, reporting an unknown option, an unknown attribute, or a value outside the ones an option accepts.

### Bug Fixes

- fix: Report an error when the `iconify` shortcode names no icon. Such a call raised a Lua error that stopped the whole render, and `_schema.yml` now marks the first argument as required. (#87)

### Refactoring

- build: Declare the vendored Lua modules in `_extensions/iconify/_dependencies.yml` and move them to `_extensions/iconify/_vendor/`, so each one names the release it came from and can be checked against it.
- build: Update the vendored schema validator to the one Quarto Wizard 3.4.0 publishes.

## 4.1.2 (2026-08-08)

### Bug Fixes

- fix: Escape an attribute value written into the HTML output. `label`, `title`, `style`, `width`, `height`, `flip`, `rotate`, and the icon name were concatenated into double-quoted attributes as they stood, so a value carrying a `"` closed its attribute early and the rest was read as markup: `title='" onload="alert(1)'` emitted a working event handler. The `fallback` text, documented as text or an emoji, was likewise written as raw HTML. Both are now escaped. Icons written the documented way render byte for byte as before.
- fix: Read a quoted attribute value in a `page-footer:` entry without warning. Quarto expands a shortcode written in a text or attribute string with a parser that hands the value over with its quote marks still attached, so `aria-hidden='true'` arrived as `'true'` and was rejected as invalid. A surrounding quote pair is now stripped when the value is read, so `aria-hidden=true`, `aria-hidden='true'`, and `aria-hidden="true"` mean the same thing wherever a shortcode is written. The same warning affected `size` and every other attribute read the same way.

## 4.1.1 (2026-08-07)

### Bug Fixes

- fix: Recover an attribute written without quotes inside a metadata field. Quarto reads a shortcode in `title:`, `subtitle:`, or a navbar `text:` with a different parser from the one it uses for the body, and that parser demotes an unquoted `key=value` to a positional argument. `{{< iconify octicon:heart-fill-16 aria-hidden='true' >}}` in a `title:` was therefore announced instead of skipped. The pair is now folded back into the attributes, so one shortcode means the same thing in a metadata field as in the body.

## 4.1.0 (2026-08-04)

### New Features

- feat: Add the `aria-hidden` attribute, marking an icon as decorative. `aria-hidden=true` omits `role`, `aria-label`, and `title` in HTML, and the `alt` text in Typst, so an icon placed beside visible text no longer doubles the accessible name of the surrounding link. It is a shortcode attribute only, with no document-level default.

### Documentation

- docs: Mark the documentation website's own footer icons decorative, so the two footer links are announced as "Quarto" and "Sponsor" rather than "Quarto Quarto" and "Heart Sponsor".

## 4.0.1 (2026-08-01)

### Bug Fixes

- fix: Honour `inline: false` written as a bare YAML boolean. The value was read as an absent option, so icons kept the `inline` attribute that the default applies.

### Documentation

- docs: Add a documentation website under `docs/`, built on the `atelier` project type and published to <https://m.canouil.dev/quarto-iconify/>, drawing its icons with the extension itself.
- docs: Trim `README.md` to a landing page pointing at the website.
- docs: Add the Pages workflow, which renders `docs/` on pull requests and deploys it from the release tag.
- docs: Add the Quarto Extensions Updates workflow, scanning `docs` for the website's own dependencies.

## 4.0.0 (2026-06-22)

### New Features

- feat: Render icons in Typst output. The SVG for each icon is retrieved from the Iconify API at render time, cached on disk, and emitted as a Typst `#image(...)`. `flip`, `rotate`, and `color` are applied by the API; `size` becomes the image height; `label`/`title` become `alt` text; `fallback` text is shown when an icon cannot be retrieved.
- feat: Cache retrieved SVGs under `.quarto/iconify-svg/` (configurable via `extensions.iconify.typst-cache`). A populated cache renders fully offline. The cache is pruned automatically and is concurrency-safe via `extensions.iconify.typst-cache-max-age` (default 30 days) and `extensions.iconify.typst-cache-max-entries` (default unlimited).

### Documentation

- docs: Document Typst output, the on-disk cache, and the cache-bounding options.

## 3.3.0 (2026-05-31)

### New Features

- feat: Add `fallback` attribute (text or emoji) shown when an icon fails to load (unknown name, offline, or CDN unreachable).
- feat: Add `extensions.iconify.preload` metadata to inject local Iconify icon-collection JSON files as `window.IconifyPreload`, enabling offline rendering of preloaded icons. Requires the iconify filter to be active.

### Bug Fixes

- fix: Deprecation warning for the top-level `iconify:` configuration now fires at least once per attribute name instead of only once per render.
- fix: Validate icon and set names against the Iconify name pattern (`^[a-z0-9]+(-[a-z0-9]+)*$`) and emit a warning when a name is invalid.
- fix: Validate `size` values; unknown keywords and malformed CSS lengths are now dropped with a warning, honouring the README contract that "no size changes are made" when invalid.

### Documentation

- docs: Document the `fallback` attribute, the offline/preload workflow, and the new input-validation behaviour.

### Refactoring

- refactor: Synchronise shared modules (`string.lua`, `logging.lua`, `metadata.lua`) with the canonical versions.

## 3.2.1 (2026-04-15)

### Refactoring

- refactor: Synchronise shared module (`logging.lua`) with canonical version.

## 3.2.0 (2026-03-23)

### Refactoring

- refactor: Replace monolithic `utils.lua` with focused modules (`string.lua`, `logging.lua`, `metadata.lua`, `pandoc-helpers.lua`, `html.lua`, `paths.lua`, `colour.lua`).

## 3.1.0 (2026-02-21)

### New Features

- feat: Add extension-provided code snippets (#53).
- feat: Add _schema.yml for configuration validation and IDE support (#49).

### Documentation

- docs: Add missing icon set prefix.
- docs: Add missing prefix for icon set.

## 3.0.3 (2026-02-11)

### Bug Fixes

- fix: Update copyright year.
- fix: Use british english spelling.

## 3.0.2 (2025-10-25)

### New Features

- feat: Update metadata in example.qmd.

### Refactoring

- refactor: Use module and enhance iconify extension (#46).

## 3.0.1 (2025-07-14)

### New Features

- feat: Add Quarto shortcode for icon rendering (#43).

### Refactoring

- refactor: Extension configuration structure under `extensions` (#44).

### Documentation

- docs: Add type hint.

## 3.0.0 (2025-05-20)

### New Features

- feat: Iconify 3.0.0, YAML defaults, and new "style" attribute (#39).

### Bug Fixes

- fix: Stringify "set" from meta.

## 2.3.1 (2025-04-05)

### New Features

- feat: Add CITATION file for project citation.

### Bug Fixes

- fix: Use output-file option.

## 2.3.0 (2025-03-22)

## 2.1.2 (2024-08-11)

### Bug Fixes

- fix: Allow to set/unset `inline` attribute (#32).

## 2.1.1 (2024-07-17)

### Bug Fixes

- fix: Add `role` attribute to `<iconify-icon>` tag for accessibility (#29).

### Documentation

- docs: Add Quarto Iconify Example for simple-icons:quarto (#25).

## 2.1.0 (2024-05-01)

### Bug Fixes

- fix: Use proper warning message for `set:icon` or `set icon` (#22).
- fix: Allow name copied from iconify website to be used (#20).

## 2.0.0 (2024-03-10)

### Bug Fixes

- fix: Title/label args (#17).

## 1.0.8 (2023-12-21)

## 1.0.7 (2023-08-27)

### Documentation

- docs: Update quarto command.
- docs: Add explicitly source, author, and license.

## 1.0.0 (2022-12-27)

### Bug Fixes

- fix: Update/Release for Quarto v1.2 (#6).

## 0.3.0 (2022-08-14)

### New Features

- feat: Brings accessibility support along with new options.

### Bug Fixes

- fix: Rm fa prefix class.

### Documentation

- docs: Tweak readme.

## 0.2.0 (2022-08-13)

### Bug Fixes

- fix: Add latex sizing example.
- fix: Add size option to shortcode.

### Style

- style: Breakline.

## 0.1.0 (2022-08-13)

### Bug Fixes

- fix: Typo.
- fix: Rm unsupported pdf format.
