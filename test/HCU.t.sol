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

    function _log(string memory name, FhevmHCUMeter memory m) internal pure {
        console2.log(string.concat("HCU | ", name), m.transaction, m.maxHandle);
        assertLt(m.transaction, TX_CAP, string.concat(name, ": tx HCU over cap"));
        assertLt(m.maxHandle, DEPTH_CAP, string.concat(name, ": depth over cap"));
    }

    function test_hcuPerFunction() public {
        // setup
        SetupArgs memory a = _args(season, C1, C2, T_1, T_2, T_3);
        resetHCU();
        vm.prank(op.addr);
        season.setup(a.caps, a.thr, a.proof);
        _log("setup", lastHCU());

        // fundPool
        token.mint(op.addr, POOL);
        resetHCU();
        vm.prank(op.addr);
        season.fundPool();
        _log("fundPool", lastHCU());

        // deposit: first, then subsequent
        vm.warp(S);
        (externalEuint64 h, bytes memory p) = encryptUint64(300e6, address(season), alice.addr);
        resetHCU();
        vm.prank(alice.addr);
        season.deposit(h, p);
        _log("deposit (first)", lastHCU());

        vm.warp(S + 1 hours);
        (h, p) = encryptUint64(50e6, address(season), alice.addr);
        resetHCU();
        vm.prank(alice.addr);
        season.deposit(h, p);
        _log("deposit (subsequent)", lastHCU());

        // refreshTier
        resetHCU();
        vm.prank(alice.addr);
        season.refreshTier();
        _log("refreshTier", lastHCU());

        // withdraw
        vm.warp(S + 2 hours);
        (h, p) = encryptUint64(10e6, address(season), alice.addr);
        resetHCU();
        vm.prank(alice.addr);
        season.withdraw(h, p);
        _log("withdraw", lastHCU());

        // ten participants in total for the batch finalize
        for (uint256 i; i < 9; ++i) {
            Account memory u = makeAccount(string.concat("user", vm.toString(i)));
            token.mint(u.addr, 100e6);
            vm.prank(u.addr);
            token.setOperator(address(season), UNTIL);
            _dep(season, u, 100e6);
            _refresh(season, u);
        }
        assertEq(season.participantCount(), 10);

        vm.warp(E);
        address[] memory one = new address[](1);
        one[0] = season.participants(0);
        resetHCU();
        season.finalize(one);
        _log("finalize (1 user)", lastHCU());

        // the other nine, in batches of 3 (a batch of 10 does not fit, see the finalize tests below)
        for (uint256 b; b < 3; ++b) {
            address[] memory batch = new address[](3);
            for (uint256 i; i < 3; ++i) {
                batch[i] = season.participants(1 + b * 3 + i);
            }
            season.finalize(batch);
        }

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

    function _tenUserSeason() internal returns (address[] memory us) {
        _ready(season);
        vm.warp(S);
        us = new address[](10);
        for (uint256 i; i < 10; ++i) {
            Account memory u = makeAccount(string.concat("batch", vm.toString(i)));
            token.mint(u.addr, 100e6);
            vm.prank(u.addr);
            token.setOperator(address(season), UNTIL);
            _dep(season, u, 100e6);
            us[i] = u.addr;
        }
        vm.warp(S + 12 hours);
        for (uint256 i; i < 10; ++i) {
            vm.prank(us[i]);
            season.refreshTier();
        }
        vm.warp(E);
    }

    /// @dev A batch of 7 fits in one transaction.
    function test_hcuFinalizeSevenUsers() public {
        address[] memory ten = _tenUserSeason();
        address[] memory us = new address[](7);
        for (uint256 i; i < 7; ++i) {
            us[i] = ten[i];
        }
        resetHCU();
        season.finalize(us);
        _log("finalize (7 users)", lastHCU());
        assertEq(season.finalizedCount(), 7);
    }

    /// @dev 8 users already exceed the cap, so 7 is the largest batch.
    function test_hcuFinalizeEightUsersExceedsTxCap() public {
        address[] memory ten = _tenUserSeason();
        address[] memory us = new address[](8);
        for (uint256 i; i < 8; ++i) {
            us[i] = ten[i];
        }
        vm.expectRevert(bytes4(keccak256("HCUTransactionLimitExceeded()")));
        season.finalize(us);
    }

    function test_hcuEmergencyWithdraw() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6);
        vm.warp(E + 7 days);
        resetHCU();
        vm.prank(alice.addr);
        season.emergencyWithdraw();
        _log("emergencyWithdraw", lastHCU());
    }

    /// @dev 10 users in one transaction exceed the 20M cap. The limit stays ON; finalize is batched instead.
    function test_hcuFinalizeTenUsersExceedsTxCap() public {
        address[] memory us = _tenUserSeason();
        vm.expectRevert(bytes4(keccak256("HCUTransactionLimitExceeded()")));
        season.finalize(us);
    }
}
