# Contributing to Termote

Thanks for your interest in Termote. Bug reports, ideas and pull requests are
welcome.

## Reporting bugs and requesting features

Open an issue on GitHub. For bugs, include:

- what you did, what you expected and what happened;
- your Termote commit (`git rev-parse --short HEAD`), Docker version and
  browser;
- relevant logs (`docker compose logs termote`), with secrets removed.

**Security vulnerabilities: never report them publicly.** Do not open an
issue or pull request for them, and do not mention them in commits or
discussions. Termote has root access to the host it runs on, so a public
vulnerability puts every install at risk before a fix exists. Report it
privately through
[GitHub's private vulnerability reporting](https://github.com/erickzanardo/termote/security/advisories/new)
instead. See [SECURITY.md](SECURITY.md) for why and how.

## Making changes

1. For anything larger than a small fix, open or comment on an issue first so
   the approach can be agreed on before you write the code.
2. Fork the repository and create a branch off `main`.
3. Set up your environment with the [development guide](docs/DEVELOPMENT.md).
4. Make your change, with tests.
5. Run the checks listed in
   [Tests and checks](docs/DEVELOPMENT.md#tests-and-checks) for the parts you
   touched.
6. Open a pull request against `main` that explains what changed and why, and
   links the issue it addresses.

## Guidelines

- **Server (Go):** keep `go test -race ./...` and `golangci-lint` passing.
- **Web app (Flutter):** follow the
  [VGV layered architecture](docs/ARCHITECTURE.md#web-portal-flutter-vgv-layered-architecture)
  used in `web/`, and keep 100% test coverage for the app and every package.
  A new package under `web/packages/` needs its own CI workflow (see
  [CI](docs/ARCHITECTURE.md#ci)).
- **User-facing strings** in the web app go in the ARB files under
  `web/lib/l10n/arb`.
- **Docs:** update the README, [SELF_HOSTING.md](docs/SELF_HOSTING.md) or
  [ARCHITECTURE.md](docs/ARCHITECTURE.md) when you change behavior,
  configuration or the API.
- **Commits:** use [Conventional Commits](https://www.conventionalcommits.org/),
  such as `feat(web): ...` or `fix(server): ...`.

## License

By contributing, you agree that your contributions are licensed under the
[MIT License](LICENSE).
