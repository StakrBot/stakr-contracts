// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {ERC20Mock} from "./mocks/ERC20Mock.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {StakrVaultFactory} from "../src/StakrVaultFactory.sol";
import {StakrVault} from "../src/StakrVault.sol";

contract StakrVaultIntegrationTest is Test {
    StakrVaultFactory public factory;
    ERC20Mock public underlying;
    ERC20Mock public rewardToken1;
    ERC20Mock public rewardToken2;
    StakrVault public vault;

    address public admin = address(0x1);
    address public feeManager = address(0x2);
    address public feeCollector = address(0x3);
    address public user1 = address(0x10);
    address public user2 = address(0x11);
    address public vaultOwner = address(0x20);

    uint256 public constant INITIAL_BALANCE = 1_000_000 * 1e18;
    uint256 public constant DEPOSIT_AMOUNT = 100_000 * 1e18;
    uint256 public constant REWARD_AMOUNT = 50_000 * 1e18;

    function setUp() public {
        // Deploy contracts
        vm.startPrank(admin);
        factory = new StakrVaultFactory();
        factory.grantRole(factory.FEE_MANAGER_ROLE(), feeManager);
        vm.stopPrank();

        // Deploy mock tokens
        underlying = new ERC20Mock(
            "Underlying Token",
            "UND",
            address(this),
            INITIAL_BALANCE
        );
        rewardToken1 = new ERC20Mock(
            "Reward Token 1",
            "RWD1",
            address(this),
            INITIAL_BALANCE
        );
        rewardToken2 = new ERC20Mock(
            "Reward Token 2",
            "RWD2",
            address(this),
            INITIAL_BALANCE
        );

        // Create StakrVault
        vm.prank(admin);
        address vaultAddress = factory.createStakrVault(
            address(underlying),
            "Test StakrVault",
            "TVault",
            "Test StakrVault Description",
            vaultOwner
        );
        vault = StakrVault(vaultAddress);

        // Distribute tokens to users
        underlying.transfer(vaultOwner, REWARD_AMOUNT);
        uint256 remainingBalance = INITIAL_BALANCE - REWARD_AMOUNT;
        underlying.transfer(user1, remainingBalance / 2);
        underlying.transfer(user2, remainingBalance / 2);
        rewardToken1.transfer(vaultOwner, INITIAL_BALANCE);
        rewardToken2.transfer(vaultOwner, INITIAL_BALANCE);
    }

    // ============ StakrVaultFactory Tests ============

    function test_CreateStakrVault() public {
        ERC20Mock newUnderlying = new ERC20Mock(
            "New Token",
            "NEW",
            address(this),
            INITIAL_BALANCE
        );

        vm.prank(admin);
        address newVault = factory.createStakrVault(
            address(newUnderlying),
            "New StakrVault",
            "NVAULT",
            "New StakrVault Description",
            address(0)
        );

        assertTrue(newVault != address(0));
        assertEq(factory.availableStakrVaults(address(newUnderlying)), 1);
        assertEq(factory.stakrVaultByIndex(address(newUnderlying), 0), newVault);
    }

    function test_CreateStakrVaultMultipleVaults() public {
        ERC20Mock newUnderlying = new ERC20Mock(
            "New Token",
            "NEW",
            address(this),
            INITIAL_BALANCE
        );

        vm.prank(admin);
        address vault1 = factory.createStakrVault(
            address(newUnderlying),
            "StakrVault 1",
            "V1",
            "StakrVault 1 Description",
            address(0)
        );

        vm.prank(admin);
        address vault2 = factory.createStakrVault(
            address(newUnderlying),
            "StakrVault 2",
            "V2",
            "StakrVault 2 Description",
            address(0)
        );

        assertEq(factory.availableStakrVaults(address(newUnderlying)), 2);
        assertEq(factory.stakrVaultByIndex(address(newUnderlying), 0), vault1);
        assertEq(factory.stakrVaultByIndex(address(newUnderlying), 1), vault2);
    }

    function test_CreateStakrVaultRevertsInvalidParams() public {
        vm.prank(admin);
        vm.expectRevert(StakrVaultFactory.StakrVaultFactoryInvalidParams.selector);
        factory.createStakrVault(address(0), "Name", "SYM", "Desc", address(0));

        vm.prank(admin);
        vm.expectRevert(StakrVaultFactory.StakrVaultFactoryInvalidParams.selector);
        factory.createStakrVault(address(underlying), "", "SYM", "Desc", address(0));

        vm.prank(admin);
        vm.expectRevert(StakrVaultFactory.StakrVaultFactoryInvalidParams.selector);
        factory.createStakrVault(address(underlying), "Name", "", "Desc", address(0));
    }

    function test_SetProtocolFee() public {
        uint256 feeOnAddReward = 100; // 1%
        uint256 feeOnLock = 50; // 0.5%

        vm.prank(feeManager);
        factory.setProtocolFee(feeOnAddReward, feeOnLock, feeCollector);

        assertEq(factory.feeOnAddReward(), feeOnAddReward);
        assertEq(factory.feeOnLock(), feeOnLock);
        assertEq(factory.feeCollector(), feeCollector);
    }

    function test_SetProtocolFeeRevertsInvalidParams() public {
        vm.prank(feeManager);
        vm.expectRevert(StakrVaultFactory.StakrVaultFactoryInvalidParams.selector);
        factory.setProtocolFee(100, 50, address(0)); // feeCollector cannot be zero if fees are set

        vm.prank(feeManager);
        vm.expectRevert(StakrVaultFactory.StakrVaultFactoryInvalidParams.selector);
        factory.setProtocolFee(201, 50, feeCollector); // exceeds MAX_ALLOWED_FEE

        vm.prank(feeManager);
        vm.expectRevert(StakrVaultFactory.StakrVaultFactoryInvalidParams.selector);
        factory.setProtocolFee(100, 201, feeCollector); // exceeds MAX_ALLOWED_FEE
    }

    // ============ Deposit and Lock Tests ============

    function test_Deposit() public {
        uint256 depositAmount = 10_000 * 1e18;

        uint256 user1Balance = underlying.balanceOf(user1);

        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        uint256 shares = vault.deposit(depositAmount, user1);
        vm.stopPrank();

        assertEq(vault.balanceOf(user1), shares);
        assertEq(underlying.balanceOf(address(vault)), depositAmount);
        assertEq(underlying.balanceOf(user1), user1Balance - depositAmount);
    }

    function test_DepositAndLock() public {
        uint256 depositAmount = 10_000 * 1e18;

        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user1);
        vm.stopPrank();

        uint256 shares = vault.balanceOf(address(vault));
        assertGt(shares, 0);
        assertEq(vault.lockedShares(user1), shares);
        assertEq(vault.balanceOf(user1), 0);
        assertEq(underlying.balanceOf(address(vault)), depositAmount);
    }

    function test_Lock() public {
        uint256 depositAmount = 10_000 * 1e18;

        // First deposit
        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        uint256 shares = vault.deposit(depositAmount, user1);

        // Then lock
        vault.lock(shares, user1);
        vm.stopPrank();

        assertEq(vault.lockedShares(user1), shares);
        assertEq(vault.balanceOf(user1), 0);
        assertEq(vault.balanceOf(address(vault)), shares);
    }

    function test_DepositAndLockWithFee() public {
        // Set protocol fee
        vm.prank(feeManager);
        factory.setProtocolFee(0, 100, feeCollector); // 1% fee on lock

        uint256 depositAmount = 10_000 * 1e18;

        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user1);
        vm.stopPrank();

        uint256 expectedFee = (depositAmount * 10 * 100) / 10000;
        uint256 expectedLocked = depositAmount * 10 - expectedFee;

        assertEq(vault.lockedShares(user1), expectedLocked);
        assertEq(vault.balanceOf(feeCollector), expectedFee);
    }

    function test_LockWithFee() public {
        // Set protocol fee
        vm.prank(feeManager);
        factory.setProtocolFee(0, 200, feeCollector); // 2% fee on lock

        uint256 depositAmount = 10_000 * 1e18;

        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        uint256 shares = vault.deposit(depositAmount, user1);

        uint256 balanceBefore = vault.balanceOf(feeCollector);
        vault.lock(shares, user1);
        vm.stopPrank();

        uint256 fee = (shares * 200) / 10000;
        assertEq(vault.balanceOf(feeCollector), balanceBefore + fee);
        assertEq(vault.lockedShares(user1), shares - fee);
    }

    function test_MultipleUsersDepositAndLock() public {
        uint256 deposit1 = 10_000 * 1e18;
        uint256 deposit2 = 20_000 * 1e18;

        vm.startPrank(user1);
        underlying.approve(address(vault), deposit1);
        vault.depositAndLock(deposit1, user1);
        vm.stopPrank();

        vm.startPrank(user2);
        underlying.approve(address(vault), deposit2);
        vault.depositAndLock(deposit2, user2);
        vm.stopPrank();

        assertGt(vault.lockedShares(user1), 0);
        assertGt(vault.lockedShares(user2), 0);
        assertGt(vault.lockedShares(user2), vault.lockedShares(user1));
    }

    // ============ Harvest Tests ============

    function test_HarvestSingleReward() public {
        uint256 depositAmount = 10_000 * 1e18;
        uint256 rewardAmount = 5_000 * 1e18;
        uint256 duration = 7 days;

        // Setup: deposit and lock
        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user1);
        vm.stopPrank();

        // Add reward
        uint256 startTime = block.timestamp + 1 days;
        uint256 endTime = startTime + duration;

        vm.startPrank(vaultOwner);
        rewardToken1.approve(address(vault), rewardAmount);
        vault.addRewardToken(
            address(rewardToken1),
            rewardAmount,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );
        vm.stopPrank();

        // Fast forward to start time
        vm.warp(startTime);

        // Fast forward half the duration
        vm.warp(startTime + duration / 2);

        // Check balances before harvest
        uint256 balanceBefore = rewardToken1.balanceOf(user1);
        uint256 vaultBalanceBefore = rewardToken1.balanceOf(address(vault));

        // Harvest
        vm.prank(user1);
        vault.harvest(user1);

        // Check balances after harvest
        uint256 balanceAfter = rewardToken1.balanceOf(user1);
        uint256 vaultBalanceAfter = rewardToken1.balanceOf(address(vault));

        assertGt(balanceAfter, balanceBefore, "User should receive rewards");
        assertLt(
            vaultBalanceAfter,
            vaultBalanceBefore,
            "Vault should have less rewards"
        );
        assertEq(
            vaultBalanceBefore - vaultBalanceAfter,
            balanceAfter - balanceBefore,
            "Rewards should be transferred correctly"
        );
    }

    function test_HarvestMultipleRewards() public {
        uint256 depositAmount = 10_000 * 1e18;
        uint256 rewardAmount1 = 5_000 * 1e18;
        uint256 rewardAmount2 = 3_000 * 1e18;
        uint256 duration = 7 days;

        // Setup: deposit and lock
        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user1);
        vm.stopPrank();

        // Add rewards
        uint256 startTime = block.timestamp + 1 days;
        uint256 endTime = startTime + duration;

        vm.startPrank(vaultOwner);
        rewardToken1.approve(address(vault), rewardAmount1);
        rewardToken2.approve(address(vault), rewardAmount2);

        vault.addRewardToken(
            address(rewardToken1),
            rewardAmount1,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );
        vault.addRewardToken(
            address(rewardToken2),
            rewardAmount2,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );
        vm.stopPrank();

        // Fast forward to start time and half duration
        vm.warp(startTime + duration / 2);

        // Check balances before harvest
        uint256 balance1Before = rewardToken1.balanceOf(user1);
        uint256 balance2Before = rewardToken2.balanceOf(user1);
        uint256 vaultBalance1Before = rewardToken1.balanceOf(address(vault));
        uint256 vaultBalance2Before = rewardToken2.balanceOf(address(vault));

        // Harvest
        vm.prank(user1);
        vault.harvest(user1);

        // Check balances after harvest
        uint256 balance1After = rewardToken1.balanceOf(user1);
        uint256 balance2After = rewardToken2.balanceOf(user1);
        uint256 vaultBalance1After = rewardToken1.balanceOf(address(vault));
        uint256 vaultBalance2After = rewardToken2.balanceOf(address(vault));

        assertGt(balance1After, balance1Before, "User should receive reward1");
        assertGt(balance2After, balance2Before, "User should receive reward2");
        assertLt(
            vaultBalance1After,
            vaultBalance1Before,
            "Vault should have less reward1"
        );
        assertLt(
            vaultBalance2After,
            vaultBalance2Before,
            "Vault should have less reward2"
        );
    }

    function test_HarvestPartialDuration() public {
        uint256 depositAmount = 10_000 * 1e18;
        uint256 rewardAmount = 10_000 * 1e18;
        uint256 duration = 10 days;

        // Setup
        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user1);
        vm.stopPrank();

        uint256 startTime = block.timestamp + 1 days;
        uint256 endTime = startTime + duration;

        vm.startPrank(vaultOwner);
        rewardToken1.approve(address(vault), rewardAmount);
        vault.addRewardToken(
            address(rewardToken1),
            rewardAmount,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );
        vm.stopPrank();

        // Fast forward 25% of duration
        vm.warp(startTime + duration / 4);

        uint256 balanceBefore = rewardToken1.balanceOf(user1);
        vm.prank(user1);
        vault.harvest(user1);
        uint256 balanceAfter = rewardToken1.balanceOf(user1);

        uint256 expectedReward = rewardAmount / 4; // Approximately 25% of rewards
        assertApproxEqRel(
            balanceAfter - balanceBefore,
            expectedReward,
            1e15,
            "Should receive ~25% of rewards"
        );
    }

    function test_HarvestFullDuration() public {
        uint256 depositAmount = 10_000 * 1e18;
        uint256 rewardAmount = 10_000 * 1e18;
        uint256 duration = 10 days;

        // Setup
        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user1);
        vm.stopPrank();

        uint256 startTime = block.timestamp + 1 days;
        uint256 endTime = startTime + duration;

        vm.startPrank(vaultOwner);
        rewardToken1.approve(address(vault), rewardAmount);
        vault.addRewardToken(
            address(rewardToken1),
            rewardAmount,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );
        vm.stopPrank();

        // Fast forward past end time
        vm.warp(endTime + 1 days);

        uint256 balanceBefore = rewardToken1.balanceOf(user1);
        vm.prank(user1);
        vault.harvest(user1);
        uint256 balanceAfter = rewardToken1.balanceOf(user1);

        assertApproxEqRel(
            balanceAfter - balanceBefore,
            rewardAmount,
            1e15,
            "Should receive all rewards"
        );
    }

    function test_HarvestMultipleTimes() public {
        uint256 depositAmount = 10_000 * 1e18;
        uint256 rewardAmount = 10_000 * 1e18;
        uint256 duration = 10 days;

        // Setup
        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user1);
        vm.stopPrank();

        uint256 startTime = block.timestamp + 1 days;
        uint256 endTime = startTime + duration;

        vm.startPrank(vaultOwner);
        rewardToken1.approve(address(vault), rewardAmount);
        vault.addRewardToken(
            address(rewardToken1),
            rewardAmount,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );
        vm.stopPrank();

        // First harvest at 25%
        vm.warp(startTime + duration / 4);
        uint256 balance1 = rewardToken1.balanceOf(user1);
        vm.prank(user1);
        vault.harvest(user1);
        uint256 harvested1 = rewardToken1.balanceOf(user1) - balance1;

        // Second harvest at 50%
        vm.warp(startTime + duration / 2);
        uint256 balance2 = rewardToken1.balanceOf(user1);
        vm.prank(user1);
        vault.harvest(user1);
        uint256 harvested2 = rewardToken1.balanceOf(user1) - balance2;

        // Third harvest at 100%
        vm.warp(endTime + 1);
        uint256 balance3 = rewardToken1.balanceOf(user1);
        vm.prank(user1);
        vault.harvest(user1);
        uint256 harvested3 = rewardToken1.balanceOf(user1) - balance3;

        assertGt(harvested1, 0, "First harvest should yield rewards");
        assertGt(harvested2, 0, "Second harvest should yield rewards");
        assertGt(harvested3, 0, "Third harvest should yield rewards");
        assertApproxEqRel(
            harvested1 + harvested2 + harvested3,
            rewardAmount,
            1e15,
            "Total harvested should equal reward amount"
        );
    }

    function test_HarvestMultipleUsers() public {
        uint256 deposit1 = 10_000 * 1e18;
        uint256 deposit2 = 20_000 * 1e18;
        uint256 rewardAmount = 10_000 * 1e18;
        uint256 duration = 10 days;

        // Setup: both users deposit and lock
        vm.startPrank(user1);
        underlying.approve(address(vault), deposit1);
        vault.depositAndLock(deposit1, user1);
        vm.stopPrank();

        vm.startPrank(user2);
        underlying.approve(address(vault), deposit2);
        vault.depositAndLock(deposit2, user2);
        vm.stopPrank();

        // Add reward
        uint256 startTime = block.timestamp + 1 days;
        uint256 endTime = startTime + duration;

        vm.startPrank(vaultOwner);
        rewardToken1.approve(address(vault), rewardAmount);
        vault.addRewardToken(
            address(rewardToken1),
            rewardAmount,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );
        vm.stopPrank();

        // Fast forward and harvest
        vm.warp(startTime + duration / 2);

        uint256 balance1Before = rewardToken1.balanceOf(user1);
        uint256 balance2Before = rewardToken1.balanceOf(user2);

        vm.prank(user1);
        vault.harvest(user1);
        vm.prank(user2);
        vault.harvest(user2);

        uint256 balance1After = rewardToken1.balanceOf(user1);
        uint256 balance2After = rewardToken1.balanceOf(user2);

        uint256 user1Reward = balance1After - balance1Before;
        uint256 user2Reward = balance2After - balance2Before;

        // User2 should get approximately 2x rewards since they have 2x locked shares
        assertApproxEqRel(
            user2Reward,
            user1Reward * 2,
            1e15,
            "User2 should get ~2x rewards"
        );
    }

    function test_HarvestNoLockedShares() public {
        // User deposits but doesn't lock
        uint256 depositAmount = 10_000 * 1e18;
        uint256 rewardAmount = 5_000 * 1e18;
        uint256 duration = 7 days;

        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.deposit(depositAmount, user1); // Deposit but don't lock
        vm.stopPrank();

        uint256 startTime = block.timestamp + 1 days;
        uint256 endTime = startTime + duration;

        vm.startPrank(vaultOwner);
        rewardToken1.approve(address(vault), rewardAmount);
        vault.addRewardToken(
            address(rewardToken1),
            rewardAmount,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );
        vm.stopPrank();

        vm.warp(startTime + duration / 2);

        uint256 balanceBefore = rewardToken1.balanceOf(user1);
        vm.prank(user1);
        vault.harvest(user1);
        uint256 balanceAfter = rewardToken1.balanceOf(user1);

        assertEq(
            balanceAfter,
            balanceBefore,
            "No rewards should be harvested without locked shares"
        );
    }

    function test_HarvestBeforeStartTime() public {
        uint256 depositAmount = 10_000 * 1e18;
        uint256 rewardAmount = 5_000 * 1e18;
        uint256 duration = 7 days;

        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user1);
        vm.stopPrank();

        uint256 startTime = block.timestamp + 1 days;
        uint256 endTime = startTime + duration;

        vm.startPrank(vaultOwner);
        rewardToken1.approve(address(vault), rewardAmount);
        vault.addRewardToken(
            address(rewardToken1),
            rewardAmount,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );
        vm.stopPrank();

        // Try to harvest before start time
        uint256 balanceBefore = rewardToken1.balanceOf(user1);
        vm.prank(user1);
        vault.harvest(user1);
        uint256 balanceAfter = rewardToken1.balanceOf(user1);

        assertEq(
            balanceAfter,
            balanceBefore,
            "No rewards should be harvested before start time"
        );
    }

    function test_HarvestUnderlyingAsReward() public {
        uint256 depositAmount = 10_000 * 1e18;
        uint256 rewardAmount = 5_000 * 1e18;
        uint256 duration = 7 days;

        // Setup
        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user1);
        vm.stopPrank();

        uint256 startTime = block.timestamp + 1 days;
        uint256 endTime = startTime + duration;

        vm.startPrank(vaultOwner);
        underlying.approve(address(vault), rewardAmount);
        vault.addRewardToken(
            address(underlying),
            rewardAmount,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );
        vm.stopPrank();

        vm.warp(startTime + duration / 2);

        uint256 balanceBefore = underlying.balanceOf(user1);
        uint256 vaultBalanceBefore = underlying.balanceOf(address(vault));

        vm.prank(user1);
        vault.harvest(user1);

        uint256 balanceAfter = underlying.balanceOf(user1);
        uint256 vaultBalanceAfter = underlying.balanceOf(address(vault));

        assertGt(
            balanceAfter,
            balanceBefore,
            "User should receive underlying rewards"
        );
        assertLt(
            vaultBalanceAfter,
            vaultBalanceBefore,
            "Vault should have less underlying"
        );
    }

    // ============ Unlock Tests ============

    function test_Unlock() public {
        uint256 depositAmount = 10_000 * 1e18;

        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user1);
        uint256 lockedSharesAmount = vault.lockedShares(user1);

        // Unlock half
        vault.unlock(lockedSharesAmount / 2, user1);
        vm.stopPrank();

        assertEq(vault.lockedShares(user1), lockedSharesAmount / 2);
        assertEq(vault.balanceOf(user1), lockedSharesAmount / 2);
    }

    function test_UnlockAndRedeem() public {
        uint256 depositAmount = 10_000 * 1e18;

        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user1);
        uint256 lockedSharesAmount = vault.lockedShares(user1);

        uint256 underlyingBefore = underlying.balanceOf(user1);
        vault.unlockAndRedeem(lockedSharesAmount, user1);
        uint256 underlyingAfter = underlying.balanceOf(user1);

        assertEq(vault.lockedShares(user1), 0);
        assertEq(vault.balanceOf(user1), 0);
        assertGt(
            underlyingAfter,
            underlyingBefore,
            "Should receive underlying back"
        );
        vm.stopPrank();
    }

    // ============ Reward Management Tests ============

    function test_AddRewardTokenWithFee() public {
        vm.prank(feeManager);
        factory.setProtocolFee(100, 0, feeCollector); // 1% fee on addReward

        uint256 rewardAmount = 10_000 * 1e18;
        uint256 duration = 7 days;
        uint256 startTime = block.timestamp + 1 days;
        uint256 endTime = startTime + duration;

        vm.startPrank(vaultOwner);
        rewardToken1.approve(address(vault), rewardAmount);

        uint256 feeCollectorBalanceBefore = rewardToken1.balanceOf(
            feeCollector
        );
        vault.addRewardToken(
            address(rewardToken1),
            rewardAmount,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );
        uint256 feeCollectorBalanceAfter = rewardToken1.balanceOf(feeCollector);

        uint256 expectedFee = (rewardAmount * 100) / 10000;
        assertEq(
            feeCollectorBalanceAfter - feeCollectorBalanceBefore,
            expectedFee
        );
        vm.stopPrank();
    }

    function test_ModifyRewardToken() public {
        uint256 rewardAmount = 10_000 * 1e18;
        uint256 additionalAmount = 5_000 * 1e18;
        uint256 duration = 7 days;
        uint256 startTime = block.timestamp + 1 days;
        uint256 endTime = startTime + duration;

        vm.startPrank(vaultOwner);
        rewardToken1.approve(address(vault), rewardAmount + additionalAmount);

        vault.addRewardToken(
            address(rewardToken1),
            rewardAmount,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );

        // Modify reward
        vault.modifyRewardToken(
            address(rewardToken1),
            additionalAmount,
            StakrVault.Settings({startTime: startTime, endTime: endTime + duration})
        );
        vm.stopPrank();

        // Check reward was modified correctly
        (uint256 amount, uint256 remainingAmount, , , bool active) = vault
            .rewards(address(rewardToken1));
        assertEq(amount, rewardAmount + additionalAmount);
        assertEq(remainingAmount, rewardAmount + additionalAmount);
        assertTrue(active);
    }

    // ============ Edge Cases ============

    function test_HarvestAfterRewardEnded() public {
        uint256 depositAmount = 10_000 * 1e18;
        uint256 rewardAmount = 10_000 * 1e18;
        uint256 duration = 7 days;

        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user1);
        vm.stopPrank();

        uint256 startTime = block.timestamp + 1 days;
        uint256 endTime = startTime + duration;

        vm.startPrank(vaultOwner);
        rewardToken1.approve(address(vault), rewardAmount);
        vault.addRewardToken(
            address(rewardToken1),
            rewardAmount,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );
        vm.stopPrank();

        // Fast forward past end time
        vm.warp(endTime + 10 days);

        uint256 balanceBefore = rewardToken1.balanceOf(user1);
        vm.prank(user1);
        vault.harvest(user1);
        uint256 balanceAfter = rewardToken1.balanceOf(user1);

        // Should still be able to harvest remaining rewards
        assertGt(
            balanceAfter,
            balanceBefore,
            "Should harvest remaining rewards"
        );
    }

    function test_ConcurrentDepositsAndHarvests() public {
        uint256 depositAmount = 10_000 * 1e18;
        uint256 rewardAmount = 10_000 * 1e18;
        uint256 duration = 7 days;

        // Both users deposit
        vm.startPrank(user1);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user1);
        vm.stopPrank();

        vm.startPrank(user2);
        underlying.approve(address(vault), depositAmount);
        vault.depositAndLock(depositAmount, user2);
        vm.stopPrank();

        // Add reward
        uint256 startTime = block.timestamp + 1 days;
        uint256 endTime = startTime + duration;

        vm.startPrank(vaultOwner);
        rewardToken1.approve(address(vault), rewardAmount);
        vault.addRewardToken(
            address(rewardToken1),
            rewardAmount,
            StakrVault.Settings({startTime: startTime, endTime: endTime})
        );
        vm.stopPrank();

        // Fast forward and both harvest
        vm.warp(startTime + duration / 2);

        uint256 balance1Before = rewardToken1.balanceOf(user1);
        uint256 balance2Before = rewardToken1.balanceOf(user2);

        vm.prank(user1);
        vault.harvest(user1);
        vm.prank(user2);
        vault.harvest(user2);

        uint256 balance1After = rewardToken1.balanceOf(user1);
        uint256 balance2After = rewardToken1.balanceOf(user2);

        uint256 user1Reward = balance1After - balance1Before;
        uint256 user2Reward = balance2After - balance2Before;

        // Both should receive approximately equal rewards
        assertApproxEqRel(
            user1Reward,
            user2Reward,
            1e15,
            "Both users should receive similar rewards"
        );
    }
}
