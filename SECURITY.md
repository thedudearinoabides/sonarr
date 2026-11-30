# Security policy

## Reporting a vulnerability

Please report security problems in this repository's build pipeline,
scripts or image configuration privately through GitHub's
[private vulnerability reporting](https://github.com/thedudearinoabides/sonarr/security/advisories/new).
Do not open a public issue.

Vulnerabilities in Sonarr itself (the application and the .NET runtime and
libraries it bundles) must be reported to the Sonarr project, see
[Sonarr's security policy](https://github.com/Sonarr/Sonarr/security/policy);
this project cannot fix them.

## What is scanned

- **Image:** every build and a daily rescan, with Trivy. Fixable MEDIUM or
  higher findings outside Sonarr's own files block a release; all findings
  are published (run summary, Security tab, signed `vuln` attestation on
  every image).
- **Code:** every push and pull request: ShellCheck (shell scripts),
  Hadolint (Dockerfile), zizmor and CodeQL (GitHub Actions workflows), and
  Trivy (secrets, misconfiguration). Results are in the Security tab.
- **Practices:** OpenSSF Scorecard, published at scorecard.dev.

## Release integrity

Images are only built and pushed from `main`, by this repository's workflow,
in a protected environment. The Sonarr archive is checked against the
SHA-256 GitHub publishes for the release asset. Every image is signed with
Sigstore (keyless) and carries an SBOM and a vulnerability attestation; see
the README for `cosign verify` commands.
