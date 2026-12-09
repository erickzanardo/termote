# Security policy

## Report vulnerabilities privately, never in public

**Do not report a security vulnerability in a public issue, pull request,
discussion, commit message or anywhere else people can read it.**

Report it privately instead, through GitHub's private vulnerability reporting:

**[Report a vulnerability](https://github.com/erickzanardo/termote/security/advisories/new)**
(or go to the repository's **Security** tab and click **Report a vulnerability**).

Only the maintainers and you can see the report.

## Why this matters for Termote

Termote is not a typical web app. To manage containers it mounts the host's
Docker socket, and **access to the Docker socket is root on the host**. So a
vulnerability in Termote, such as a login bypass, a session flaw, a way to
reach the API without logging in or a way to escape the terminal, is usually
**a way to take over the whole server** Termote runs on.

Termote is meant to be reached from a browser anywhere, so most installs face
the internet. A vulnerability made public before a fix is available gives
attackers a recipe to use against every one of those servers, while the people
running them have nothing to update to.

Reporting privately lets us:

1. confirm the problem and understand its impact;
2. prepare and test a fix without revealing the problem;
3. release the fix and tell operators to update;
4. only then publish the details, in a GitHub security advisory that credits
   you, unless you prefer to stay anonymous.

That way, by the time anyone outside learns about the vulnerability, the fix
is already there for everyone to install.

## What to include

- A description of the vulnerability and what an attacker can do with it.
- Steps to reproduce it, or a proof of concept.
- The Termote commit you tested (`git rev-parse --short HEAD`) and anything
  specific about your setup (reverse proxy, Docker version, browser).
- Whether the attacker needs to be logged in.

If you are not sure whether something is a vulnerability, report it privately
anyway. A private report that turns out to be harmless costs nothing; a public
one that turns out to be real can put every install at risk.

## What happens next

- We acknowledge the report and keep you updated in the private advisory.
- We work on the fix there, together with you if you want.
- Once a fix is released, we publish the advisory and credit you.

Please do not disclose the vulnerability anywhere until the advisory is
published.

## Supported versions

Termote has no tagged release yet. Fixes go to the `main` branch; keep your
install up to date with `git pull && docker compose up -d --build`.

## For contributors and maintainers

When fixing a vulnerability, keep it private until the fix is released:

- Work in the private advisory's temporary private fork, not in a public
  branch or pull request.
- Do not describe the vulnerability in public issues, pull request titles or
  descriptions, commit messages or code comments before the advisory is
  published.
- If you find a vulnerability while working on something else, stop and
  report it through the link above instead of fixing it in a public pull
  request.

## Not a vulnerability

These are how Termote is designed, and are documented in the
[self-hosting guide](docs/SELF_HOSTING.md#security):

- A logged-in user can control the host through Docker. Termote gives its user
  a shell and Docker access by design; protect the login.
- Containers created by Termote share the host's kernel and are not a sandbox.

Problems with these protections, however, *are* vulnerabilities: for
example, a way to use Docker or reach the host **without** logging in.
