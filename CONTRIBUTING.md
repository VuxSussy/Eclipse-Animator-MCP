# Contributing

Issues and pull requests are welcome, including small docs fixes.

## Reporting a bug

Open an [issue](https://github.com/VuxSussy/Eclipse-Animator-MCP/issues) and tell us what you asked the AI to do and what happened instead. Include the rig type (R6, R15, custom or bone rig), your OS, `node -v`, the AI client you use and any error the tool returned.

## Setup

1. Install [Node.js](https://nodejs.org) 20 or newer and run `npm install`.
2. Run `node setup.js` to install the Studio plugin and register the server (see [Setup](README.md#setup)).
3. For the Luau tests, install [Rokit](https://github.com/rojo-rbx/rokit) and run `rokit install` to get Lune.

## Where things are

| Path | Contents |
|---|---|
| `server.js` | MCP tools, prompts and resources |
| `studio-bridge.js` | HTTP bridge on `127.0.0.1:44755` that the Studio plugin polls |
| `compact.js`, `edit.js`, `enhance.js` | Compact tool output, `edit_animation` ops and smoothing |
| `plugin/` | Studio plugin (`EclipseAnimatorMCP.server.luau`), scenes and VFX |
| `plugin/R6/`, `r6-guide/` | R6 kit, mostly copied from upstream |
| `camera-guide/`, `vfx-guide/`, `cinematic-guide/` | Pages served by the `guide` tool |
| `examples/` | In-game scripts that play saved clips and scenes |
| `test/` | Lune tests for the plugin and R6 modules |

## Before opening a pull request

Both test suites should pass:

```bash
npm test
npm run test:r6
```

If you have Studio open, try the change with a real AI client too and say in the PR what you tried. Keep each PR to one change, and update the README if behaviour changes.

## Things to watch

The model reads every tool description and result, so keep descriptions short and results compact, and leave out default values. `npm test` fails when `tools/list` or the server instructions go over their size budget. Raise the budget only if the extra text earns its place.

`npm run sync-r6` overwrites the `plugin/R6` modules listed in `scripts/sync-r6.js`, `r6-guide/SKILL.md` and `r6-guide/references/`. Send fixes for those to [ultimate-r6-animation-design](https://github.com/VuxSussy/ultimate-r6-animation-design). `r6-guide/quick.md` belongs to this repo.

Users only get plugin changes after they run `node setup.js` again. If a change breaks compatibility between server and plugin, bump `REQUIRED_PROTOCOL` in `studio-bridge.js` and `PROTOCOL` in the plugin together.

A tool may overwrite a clip only when the user passes `overwrite`, and it must not change Eclipse Animator project data in place.

Many users don't code. Error messages should say what went wrong and what to try next, in plain words.

## License

Contributions are released under the [MIT License](LICENSE).
