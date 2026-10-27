<div align="center">

[简体中文](CONTRIBUTING.md) · **English**

</div>

# Contributing to OnTheWay

Issues with bug reports or suggestions and pull requests with improvements are welcome. Keep changes focused, and explain the problem, the user-visible result, and how you verified the change.

## Development and checks

Local development requires macOS, Xcode Command Line Tools, and Node.js 26.8.1 or later. No npm dependencies need to be installed.

```sh
npm run check
npm test
npm run test:macos
npm run build:macos
```

`test:macos` requires an interactive macOS desktop session. GitHub Actions checks service logic, standalone builds, and running the app after relocation. These checks do not replace testing against real Agent interfaces. See the [distribution guide](docs/distribution.en.md) for packaging instructions.

## Progress, permissions, and resource usage

- Do not read an Agent's tasks or enable launch-with-Agent behavior without the user's authorization.
- Percentages are estimates. Do not present elapsed time alone as real progress, or treat a finished task as proof that its output has been independently verified.
- Keep parallel tasks in a stable order, and prevent completed tasks from reappearing when the interface becomes visible again.
- Reduce animation and interface overhead when windows are hidden or covered, while preserving timely task monitoring and immediate restoration.
- Add regression tests for new behavior. Do not commit real conversations, command output, access tokens, or personal directories to the repository.

## Custom Modes

The existing JSON configuration supports changing colors, speed, and spacing for supported renderers without recompiling the app. Adding a renderer requires source changes and a rebuild; the project currently has no asset-based skin pack interface. See [skins/README.en.md](skins/README.en.md) for the format and examples.

## Licensing

Before submitting a contribution, make sure you have the right to provide it. Unless explicitly stated otherwise, code contributions are provided under the project's Apache-2.0 license. Preserve existing attribution and third-party notices.

The Milk Frog model and animation assets have separate non-commercial restrictions and are not covered by Apache-2.0. When adding images, models, or fonts, include their sources and licenses. Open-sourcing the code does not change the licenses of third-party assets.
