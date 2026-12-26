// SPDX-License-Identifier: BSD-3-Clause-Clear
pragma solidity ^0.8.27;

import {console2} from "forge-std/console2.sol";
import {FhevmHCUMeter} from "@fhevm/forge/IFhevm.sol";
import {Plaintexts} from "@fhevm/forge/LibPlaintexts.sol";
import {externalEuint64} from "encrypted-types/EncryptedTypes.sol";
import {SealedSeason} from "../contracts/SealedSeason.sol";
import {SealedSeasonHarness} from "./SealedSeason.t.sol";

/// @dev HCU per function on the local @fhevm/forge cleartext stack, with the HCU limits left ON. The token is the
/// OZ ERC7984 mock, so deposit, withdraw, claim and fundPool include a real ERC7984 transfer. Protocol caps:
/// 20M per transaction, 5M depth.
contract SealedSeasonHCUTest is SealedSeasonHarness {
    uint256 constant TX_CAP = 20_000_000;
    uint256 constant DEPTH_CAP = 5_000_000;
    uint256 constant MAX_BATCH = 6;

    function _log(string memory name, FhevmHCUMeter memory m) internal pure {
        console2.log(string.concat("HCU | ", name), m.transaction, m.maxHandle);
        assertLt(m.transaction, TX_CAP, string.concat(name, ": tx HCU over cap"));
        assertLt(m.maxHandle, DEPTH_CAP, string.concat(name, ": depth over cap"));
    }

    function _measureDeposit(string memory name) internal {
        (externalEuint64 h, externalEuint64 l, bytes memory p) = _enc(season, alice, 50e6, 20e6);
        resetHCU();
        vm.prank(alice.addr);
        season.deposit(h, l, p);
        _log(name, lastHCU());
    }

    function _measureWithdraw(string memory name) internal {
        (externalEuint64 h, bytes memory p) = encryptUint64(10e6, address(season), alice.addr);
        resetHCU();
        vm.prank(alice.addr);
        season.withdraw(h, p);
        _log(name, lastHCU());
    }

    function _measureFinalize(string memory name, address[] memory us) internal returns (FhevmHCUMeter memory m) {
        resetHCU();
        season.finalize(us);
        m = lastHCU();
        _log(name, m);
    }

    function test_hcuPerFunction() public {
        SetupArgs memory a = _args(season, T_1, T_2, T_3);
        resetHCU();
        vm.prank(op.addr);
        season.setup(a.thr, a.proof);
        _log("setup", lastHCU());

        token.mint(op.addr, POOL);
        resetHCU();
        vm.prank(op.addr);
        season.fundPool();
        _log("fundPool", lastHCU());

        vm.warp(S);
        _measureDeposit("deposit (first)");
        _measureDeposit("deposit (subsequent, same second)");
        vm.warp(S + 1 hours);
        _measureDeposit("deposit (subsequent, accrual pending)");
        _measureWithdraw("withdraw (same second)");
        vm.warp(S + 2 hours);
        _measureWithdraw("withdraw (accrual pending)");

        vm.warp(S + 3 hours);
        resetHCU();
        vm.prank(alice.addr);
        season.refreshTier();
        _log("refreshTier (accrual pending)", lastHCU());

        vm.warp(E);
        address[] memory one = new address[](1);
        one[0] = alice.addr;
        _measureFinalize("finalize (1 user)", one);

        resetHCU();
        season.requestReveal();
        _log("requestReveal", lastHCU());

        (Plaintexts memory pt, bytes memory proof) = decryptPublicWithSignatures(season.revealHandles());
        resetHCU();
        season.submitReveal(pt.abiEncoded(), proof);
        _log("submitReveal", lastHCU());

        resetHCU();
        vm.prank(alice.addr);
        season.claim();
        _log("claim", lastHCU());
        assertTrue(season.rewardsEnabled());
    }

    function _user(string memory name) internal returns (Account memory u) {
        u = makeAccount(name);
        token.mint(u.addr, 100e6);
        vm.prank(u.addr);
        token.setOperator(address(season), UNTIL);
    }

    /// @dev Worst state: both parts nonzero, a tier already set, and accrual still pending at finalize.
    function _worstSeason(uint256 n) internal returns (address[] memory us) {
        _ready(season);
        vm.warp(S);
        Account[] memory accs = new Account[](n);
        us = new address[](n);
        for (uint256 i; i < n; ++i) {
            accs[i] = _user(string.concat("batch", vm.toString(i)));
            _dep(season, accs[i], 100e6, 40e6);
            us[i] = accs[i].addr;
        }
        vm.warp(S + 12 hours);
        for (uint256 i; i < n; ++i) {
            _refresh(season, accs[i]);
        }
        vm.warp(E);
    }

    function test_hcuFinalizeMaxBatch() public {
        address[] memory us = _worstSeason(MAX_BATCH);
        _measureFinalize("finalize (max batch)", us);
        assertEq(season.finalizedCount(), MAX_BATCH);
    }

    /// @dev One more user than MAX_BATCH exceeds the 20M cap, so MAX_BATCH is the largest batch. The limit stays ON.
    function test_hcuFinalizeOverMaxBatchReverts() public {
        address[] memory us = _worstSeason(MAX_BATCH + 1);
        vm.expectRevert(bytes4(keccak256("HCUTransactionLimitExceeded()")));
        season.finalize(us);
    }

    /// @dev The cost does not depend on what a user holds: zero parts, one part or both, refreshed or not, first
    /// batch or a later one. So there is no cheap or expensive state to plan batches around.
    function test_hcuFinalizeCostIsIndependentOfUserState() public {
        _ready(season);
        vm.warp(S);
        Account[4] memory accs = [_user("zero"), _user("flexOnly"), _user("lockedOnly"), _user("both")];
        _dep(season, accs[0], 0, 0);
        _dep(season, accs[1], 100e6, 0);
        _dep(season, accs[2], 100e6, 100e6);
        _dep(season, accs[3], 100e6, 40e6);
        vm.warp(S + 12 hours);
        _refresh(season, accs[3]);
        vm.warp(E);
        string[4] memory names = ["zero/zero, first batch", "flexible only", "locked only", "both, refreshed"];
        uint256 first;
        uint256 depth;
        for (uint256 i; i < 4; ++i) {
            address[] memory one = new address[](1);
            one[0] = accs[i].addr;
            FhevmHCUMeter memory m = _measureFinalize(string.concat("finalize (1 user: ", names[i], ")"), one);
            if (i == 0) (first, depth) = (m.transaction, m.maxHandle);
            assertEq(m.transaction, first);
            assertEq(m.maxHandle, depth);
        }
    }

    function test_hcuEmergencyWithdraw() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6, 40e6);
        vm.warp(E + 7 days);
        resetHCU();
        vm.prank(alice.addr);
        season.emergencyWithdraw();
        _log("emergencyWithdraw", lastHCU());
    }

    function test_hcuClaimRewardsDisabled() public {
        _setup(season); // never funded in full: the token moves 0 and rewards are off
        vm.prank(op.addr);
        season.fundPool();
        vm.warp(S);
        _dep(season, alice, 100e6, 40e6);
        _reveal(season);
        assertFalse(season.rewardsEnabled());
        resetHCU();
        vm.prank(alice.addr);
        season.claim();
        _log("claim (rewards disabled)", lastHCU());
    }
}
