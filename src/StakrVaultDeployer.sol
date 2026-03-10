// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "./StakrVault.sol";

contract StakrVaultDeployer {
    /**
     * @dev Deploys a StakrVault
     * @param underlying The token used as underlying in the ERC4626 StakrVault
     * @param _name Name of the created StakrVault
     * @param _symbol Ticker of the created StakrVault
     * @param _description Description of the created StakrVault
     * @param index Index of the created StakrVault in Factory `_stakrVaults`
     * @param owner Owner of the creted StakrVault. Can be zero address
     *
     * @notice Precalculates the address of the created StakrVault by calculating the keccak of the underlying and the index of the StakrVault
    */
    function deploy(
        address underlying,
        string memory _name,
        string memory _symbol,
        string memory _description,
        uint256 index,
        address owner
    ) internal returns (address vault) {
        vault = address(
            new StakrVault{salt: keccak256(abi.encode(underlying, index))}(underlying, _name, _symbol, _description, owner)
        );
    }
}
