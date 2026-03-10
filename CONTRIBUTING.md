# Contributing to Stakr Contracts

Thank you for your interest in contributing to Stakr. This document outlines how to propose changes, report issues, and work with the codebase.

## Code of Conduct

Be respectful and constructive. We aim to keep the community inclusive and focused on building secure, useful DeFi infrastructure.

## How to Contribute

### Reporting Bugs

- Open an issue with the **Bug** template.
- Include: Solidity/Foundry versions, steps to reproduce, expected vs actual behavior, and relevant logs or test snippets.

### Suggesting Features

- Open an issue with the **Feature request** template.
- Describe the use case, proposed API or behavior, and how it fits with existing Stakr design (ERC-4626, multi-reward, factory).

### Pull Requests

1. **Fork** the repository and create a branch from `main` (or default branch).
2. **Follow existing style** — run `forge fmt` and keep naming consistent with the codebase.
3. **Add or update tests** for new behavior; ensure `forge test` passes.
4. **Update docs** (README, inline NatSpec) if you change public APIs or behavior.
5. **Open a PR** with a clear title and description; reference any related issues.

### Scope

- **In scope:** Bug fixes, gas optimizations, clearer NatSpec, tests, and documentation.
- **Larger changes** (new features, breaking API changes) should be discussed in an issue first so we can align on design and security implications.

## Development Setup

- Install [Foundry](https://book.getfoundry.sh/getting-started/installation).
- Clone the repo and run `forge build` and `forge test`.
- Use `forge snapshot` to check gas impact of changes.

## Security

If you believe you’ve found a security vulnerability, do **not** open a public issue. See [SECURITY.md](./SECURITY.md) for how to report it privately.

Thank you for contributing to Stakr.
