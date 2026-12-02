# Iconify Extension for Quarto

`iconify` is an extension for Quarto that draws any of the [Iconify](https://iconify.design) icons, over two hundred thousand of them across more than a hundred sets, from a single shortcode.

Works in HTML and in Typst.

## Installation

```bash
quarto add mcanouil/quarto-iconify@4.2.3
```

This will install the extension under the `_extensions` subdirectory.

If you're using version control, you will want to check in this directory.

## Turning it off

Set `enabled: false` under `extensions.iconify` to switch the extension off.
Do this in the front matter of one page, or in `_quarto.yml` for a whole project.

```yaml
extensions:
  iconify:
    enabled: false
```

A page with the switch off renders no icons and loads no preload script.
The default is `true`.

## Documentation

The full documentation lives at <https://m.canouil.dev/quarto-iconify/>: the shortcode syntax, every attribute, document defaults, offline preloading, and the Typst SVG cache.

[`example.qmd`](example.qmd) is a short, standalone starting point you can copy.

## Licence

[MIT](https://github.com/mcanouil/quarto-iconify?tab=MIT-1-ov-file#readme).
