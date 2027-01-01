# Code signing policy

**NAS Hopper 1.0.0 remains unsigned.** We have submitted an application to [SignPath Foundation](https://signpath.org/). No certificate or sponsorship has been granted. The following credit applies only if the project is accepted and a release is explicitly marked as signed.

> Free code signing provided by [SignPath.io](https://about.signpath.io/), certificate by [SignPath Foundation](https://signpath.org/).

## Responsibilities

| Role | Account | Responsibility |
| --- | --- | --- |
| Author | [whatsphone-creator](https://github.com/whatsphone-creator) | Maintain source code, build scripts and dependencies. |
| Reviewer | [whatsphone-creator](https://github.com/whatsphone-creator) | Review external changes, including workflow changes, before merging. |
| Release approver | [whatsphone-creator](https://github.com/whatsphone-creator) | Verify the commit, tests and artifacts and approve each signing request manually. |

These roles currently belong to the same maintainer. Multi-factor authentication is required for repository and signing access. Signing must remain disabled until the project is approved and the accounts meet these requirements.

## Scope

Only NAS Hopper binaries built from reviewed source in the [Windows workflow](.github/workflows/windows.yml) are candidates for signing. Their product name must be **NAS Hopper** and their product version must match `version.txt`. The application uses separately installed rclone and WinFsp. Neither component is submitted for signing by this project.

Verify the [download checksums](docs/checksums.md) before installation. Checksums alone cannot authenticate a publisher. For details about local settings, storage providers and optional update checks, see the [privacy policy](PRIVACY.md).
