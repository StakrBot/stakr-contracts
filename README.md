# Stakr — ERC-4626 Vaults with Multi-Reward Staking

[![Solidity](https://img.shields.io/badge/Solidity-0.8.24-blue.svg)](https://soliditylang.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](./LICENSE)

**Stakr** is a set of auditable, gas-efficient smart contracts for ERC-4626 tokenized vaults with **multi-reward staking**. Users deposit an underlying asset, receive vault shares, and can optionally lock those shares to earn multiple reward tokens over configurable time windows.

---

## Features

- **ERC-4626 compliant** — Standard vault interface; composable with DeFi protocols and front-ends.
- **Multi-reward staking** — Support for up to 25 reward tokens per vault (e.g. governance tokens, incentives).
- **Configurable reward schedules** — Per-reward start/end times and amounts.
- **Optional locking** — Users can deposit and lock in one tx; locking is optional.
- **Protocol fees** — Optional fee-on-reward and fee-on-lock, configurable via factory roles.
- **Deterministic deployment** — Vault addresses derived from underlying + index for integration and tooling.

---

## Architecture

```
StakrVaultFactory
├── createStakrVault(underlying, name, symbol, description, owner)
├── availableStakrVaults(underlying)
├── stakrVaultByIndex(underlying, index)
├── setProtocolFee(feeOnAddReward, feeOnLock, feeCollector)  [FEE_MANAGER_ROLE]
└── (uses StakrVaultDeployer for CREATE2 deployment)

StakrVault (ERC-4626 + rewards)
├── deposit / redeem / mint / withdraw
├── depositAndLock(assets, user)
├── lock(shares, user) / unlock(shares, user)
├── unlockAndRedeem(shares, receiver)
├── addRewardToken(token, amount, settings)
├── modifyRewardToken(token, amount, settings)
├── harvest(user)
└── updateStakrVault()
```

- **StakrVaultFactory** — Deploys and indexes StakrVaults per underlying; holds protocol fee configuration and `FEE_MANAGER_ROLE`.
- **StakrVault** — Single-asset ERC-4626 vault; users lock shares to earn rewards; reward logic uses accumulated-rewards-per-share (Masterchef-style).
- **StakrVaultDeployer** — Internal CREATE2 deployer used by the factory.
- **StakrVaultPeriphery** — View helper for underlying token metadata (name, symbol, decimals).

---

## Requirements

- [Foundry](https://book.getfoundry.sh/getting-started/installation) (Forge, Cast, Anvil)
- Solidity 0.8.24

---

## Quick Start

### Build

```bash
forge build
```

### Test

```bash
forge test
```

### Gas snapshot

```bash
forge snapshot
```

---

## Project Layout

```
stakr-contracts/
├── src/
│   ├── StakrVault.sol           # ERC-4626 vault + multi-reward staking
│   ├── StakrVaultFactory.sol    # Factory, fee config, vault indexing
│   ├── StakrVaultDeployer.sol   # CREATE2 vault deployment
│   ├── StakrVaultPeriphery.sol  # View helpers for underlying metadata
│   ├── NoDelegateCall.sol       # No delegate call modifier
│   └── libraries/
│       ├── ERC4626.sol         # ERC-4626 implementation
│       ├── IERC4626.sol
│       └── Math.sol            # MulDiv, rounding, trySub
├── test/
│   ├── StakrVaultIntegration.t.sol
│   └── mocks/
│       └── ERC20Mock.sol
├── docs/                        # Additional documentation
├── foundry.toml
├── LICENSE
└── README.md
```

---

## Usage

### Deploying a new vault

1. Deploy **StakrVaultFactory** (once per chain).
2. Call `createStakrVault(underlying, name, symbol, description, owner)`.
3. Optionally configure protocol fees via `setProtocolFee` (requires `FEE_MANAGER_ROLE`).

### Adding rewards

- Vault **owner** (or any address if owner is `address(0)`) calls `addRewardToken(token, amount, settings)` with `Settings{ startTime, endTime }`.
- Reward tokens must be ERC-20; the vault’s own share token cannot be a reward.
- Use `modifyRewardToken` to extend duration or add more amount for an existing reward.

### User flows

- **Deposit only:** `deposit(assets, receiver)` (standard ERC-4626).
- **Deposit and lock:** `depositAndLock(assets, user)`.
- **Lock existing shares:** `lock(shares, user)` (caller must have approved the vault).
- **Harvest:** `harvest(user)` to claim pending rewards.
- **Unlock:** `unlock(shares, user)` then optionally `unlockAndRedeem(shares, receiver)` to get underlying back.

---

## Security & Audits

- This repository is intended for community review and integration.
- Before mainnet use, consider a professional audit and bug bounties.
- See [SECURITY.md](./SECURITY.md) for reporting vulnerabilities.

---

## License

MIT. See [LICENSE](./LICENSE).

---

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](./CONTRIBUTING.md) for guidelines and open an issue before large changes.
