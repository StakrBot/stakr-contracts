// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

interface IUnderlyingData {
    function name() external view returns(string memory);
    function symbol() external view returns(string memory);
    function decimals() external view returns(uint256);
}

contract StakrVaultPeriphery {
    function underlyingData(address _underlying) external view returns(string memory, string memory, uint256) {
        IUnderlyingData token = IUnderlyingData(_underlying);

        return (token.name(), token.symbol(), token.decimals());
    }
}
