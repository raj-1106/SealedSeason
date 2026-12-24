// SPDX-License-Identifier: BSD-3-Clause-Clear
pragma solidity ^0.8.27;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {EncryptedInput} from "@fhevm/forge/LibEncryptedInput.sol";
import {Plaintexts} from "@fhevm/forge/LibPlaintexts.sol";
import {ICleartextACL, ACL_ADDRESS} from "@fhevm/forge/_host/ForgeFhevmDeploy.sol";
import {euint8, euint64, externalEuint64} from "encrypted-types/EncryptedTypes.sol";
import {SealedSeason} from "../contracts/SealedSeason.sol";
import {MockCUSDC} from "./mocks/MockCUSDC.sol";
import {FixedWeightSeason} from "./mocks/FixedWeightSeason.sol";

/// @dev Shared fixture. Default season: 5 daily epochs, pool 1000 cUSDC (6 decimals), weights from the real
/// randEuint64 mock in [4,12). Caps c1 = 1e14 (acc units: base units x seconds), c2 = 3 check-ins.
abstract contract SealedSeasonHarness is TestFhevm {
    uint64 constant T0 = 1_000_000;
    uint64 constant S = T0 + 10_000;
    uint64 constant L = 1 days;
    uint64 constant N = 5;
    uint64 constant E = S + N * L;
    uint64 constant POOL = 1_000e6;
    uint48 constant UNTIL = type(uint48).max;
    uint64 constant C1 = 1e14;
    uint64 constant C2 = 3;
    uint64 constant T_1 = 1e14;
    uint64 constant T_2 = 5e14;
    uint64 constant T_3 = 1e15;
    uint64 constant MIN_ACC = 1_000;
    uint64 constant MAX_C1 = 1e14;
    uint32 constant MAX_P = 100;

    MockCUSDC token;
    SealedSeason season;
    Account op;
    Account alice;
    Account bob;
    Account carol;
    Account stranger;

    struct SetupArgs {
        externalEuint64[2] caps;
        externalEuint64[3] thr;
        bytes proof;
    }

    function setUp() public virtual override {
        super.setUp();
        op = makeAccount("operator");
        alice = makeAccount("alice");
        bob = makeAccount("bob");
        carol = makeAccount("carol");
        stranger = makeAccount("stranger");
        vm.warp(T0);
        token = new MockCUSDC();
        season = _newSeason();
        token.mint(alice.addr, 1_000e6);
        token.mint(bob.addr, 1_000e6);
        token.mint(carol.addr, 1_000e6);
        _approve(season);
    }

    // ---- fixture helpers ----

    function _newSeason() internal returns (SealedSeason s) {
        s = _newSeasonWith(MIN_ACC, MAX_C1, MAX_P);
    }

    function _newSeasonWith(uint64 minAcc, uint64 maxC1, uint32 maxP) internal returns (SealedSeason s) {
        vm.prank(op.addr);
        s = new SealedSeason(address(token), S, E, L, POOL, [uint64(4), 4, 4], [uint8(3), 3, 3], minAcc, maxC1, maxP);
    }

    function _newFixed(uint64 epochLen, uint64 pool, uint64[3] memory w) internal returns (FixedWeightSeason s) {
        vm.prank(op.addr);
        s = new FixedWeightSeason(
            address(token),
            S,
            S + N * epochLen,
            epochLen,
            pool,
            [uint64(1), 1, 1],
            [uint8(1), 1, 1],
            w,
            MIN_ACC,
            MAX_C1,
            MAX_P
        );
    }

    function _approve(SealedSeason s) internal {
        Account[4] memory us = [op, alice, bob, carol];
        for (uint256 i; i < 4; ++i) {
            vm.prank(us[i].addr);
            token.setOperator(address(s), UNTIL);
        }
    }

    function _args(SealedSeason s, uint64 c1, uint64 c2, uint64 t1, uint64 t2, uint64 t3)
        internal
        returns (SetupArgs memory a)
    {
        EncryptedInput memory e = encryptValues(
            tvUint64(c1), tvUint64(c2), tvUint64(t1), tvUint64(t2), tvUint64(t3), address(s), op.addr
        );
        a.caps = [e.externalEuint64At(0), e.externalEuint64At(1)];
        a.thr = [e.externalEuint64At(2), e.externalEuint64At(3), e.externalEuint64At(4)];
        a.proof = e.inputProof();
    }

    function _setup(SealedSeason s, uint64 c1, uint64 c2, uint64 t1, uint64 t2, uint64 t3) internal {
        SetupArgs memory a = _args(s, c1, c2, t1, t2, t3);
        vm.prank(op.addr);
        s.setup(a.caps, a.thr, a.proof);
    }

    function _setup(SealedSeason s) internal {
        _setup(s, C1, C2, T_1, T_2, T_3);
    }

    function _fund(SealedSeason s) internal {
        token.mint(op.addr, s.pool());
        vm.prank(op.addr);
        s.fundPool();
    }

    function _ready(SealedSeason s) internal {
        _setup(s);
        _fund(s);
    }

    function _dep(SealedSeason s, Account memory a, uint64 amt) internal {
        (externalEuint64 h, bytes memory p) = encryptUint64(amt, address(s), a.addr);
        vm.prank(a.addr);
        s.deposit(h, p);
    }

    function _wd(SealedSeason s, Account memory a, uint64 amt) internal {
        (externalEuint64 h, bytes memory p) = encryptUint64(amt, address(s), a.addr);
        vm.prank(a.addr);
        s.withdraw(h, p);
    }

    function _refresh(SealedSeason s, Account memory a) internal {
        vm.prank(a.addr);
        s.refreshTier();
    }

    function _claim(SealedSeason s, Account memory a) internal {
        vm.prank(a.addr);
        s.claim();
    }

    function _finalizeAll(SealedSeason s) internal {
        address[] memory us = new address[](s.participantCount());
        for (uint256 i; i < us.length; ++i) {
            us[i] = s.participants(i);
        }
        s.finalize(us);
    }

    /// @dev Warps to the end, finalizes everyone and requests the reveal. Returns the KMS cleartexts and proof.
    function _prepReveal(SealedSeason s) internal returns (bytes memory clear, bytes memory proof) {
        vm.warp(s.end());
        _finalizeAll(s);
        s.requestReveal();
        Plaintexts memory p;
        (p, proof) = decryptPublicWithSignatures(s.revealHandles());
        clear = p.abiEncoded();
    }

    function _reveal(SealedSeason s) internal {
        (bytes memory clear, bytes memory proof) = _prepReveal(s);
        s.submitReveal(clear, proof);
    }

    function _tokBal(Account memory a) internal returns (uint64) {
        return decrypt(token.confidentialBalanceOf(a.addr), address(token), a.key);
    }

    function _d(SealedSeason s, euint64 h, Account memory a) internal returns (uint64) {
        return decrypt(h, address(s), a.key);
    }

    function _allowed(euint64 h, address who) internal view returns (bool) {
        return ICleartextACL(ACL_ADDRESS).isAllowed(euint64.unwrap(h), who);
    }

    function _allowed8(euint8 h, address who) internal view returns (bool) {
        return ICleartextACL(ACL_ADDRESS).isAllowed(euint8.unwrap(h), who);
    }

    /// @dev External wrappers so expectRevert can catch a decrypt that the ACL refuses.
    function tryDecrypt64(euint64 h, address c, uint256 k) external returns (uint64) {
        return decrypt(h, c, k);
    }

    function tryDecrypt8(euint8 h, address c, uint256 k) external returns (uint8) {
        return decrypt(h, c, k);
    }

    /// @dev Points recomputed in plain Solidity from the revealed parameters and the user's decrypted acc.
    function _expectedP(SealedSeason s, Account memory a) internal returns (uint256 p) {
        uint256 acc = _d(s, s.accHandle(a.addr), a);
        uint256 f1 = acc < s.revealedCaps(0) ? acc : s.revealedCaps(0);
        uint256 ci = s.checkins(a.addr);
        uint256 f2 = ci < s.revealedCaps(1) ? ci : s.revealedCaps(1);
        p = s.revealedWeights(0) * f1;
        if (acc >= s.minAcc()) p += s.revealedWeights(1) * f2 + (s.held(a.addr) ? s.revealedWeights(2) : 0);
    }
}

contract SealedSeasonTest is SealedSeasonHarness {
    // ---- happy path ----

    function test_happyPath_realWeights_rewardsMatchFormula() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 300e6);
        vm.warp(S + 12 hours);
        _refresh(season, alice);
        vm.warp(S + 1 days);
        _dep(season, bob, 100e6);
        vm.warp(S + 1 days + 12 hours);
        _refresh(season, alice);
        _refresh(season, bob);
        vm.warp(S + 2 days + 12 hours);
        _refresh(season, alice);
        _refresh(season, bob);
        vm.warp(S + 3 days + 12 hours);
        _refresh(season, alice);
        vm.warp(S + 4 days + 12 hours);
        _refresh(season, alice);

        _reveal(season);
        assertTrue(season.revealed());
        assertTrue(season.rewardsEnabled());
        assertEq(season.fundedClear(), POOL);

        uint256 pA = _expectedP(season, alice);
        uint256 pB = _expectedP(season, bob);
        assertGt(pA, 0);
        assertGt(pB, 0);
        assertEq(pA + pB, season.totalClear());

        uint64 prinA = _d(season, season.balanceHandle(alice.addr), alice);
        uint64 prinB = _d(season, season.balanceHandle(bob.addr), bob);
        assertEq(prinA, 300e6);
        assertEq(prinB, 100e6);
        uint64 balA = _tokBal(alice);
        uint64 balB = _tokBal(bob);

        _claim(season, alice);
        _claim(season, bob);

        uint256 expA = pA * POOL / season.totalClear();
        uint256 expB = pB * POOL / season.totalClear();
        assertEq(_d(season, season.rewardHandle(alice.addr), alice), expA);
        assertEq(_d(season, season.rewardHandle(bob.addr), bob), expB);
        assertEq(_tokBal(alice), balA + expA + prinA);
        assertEq(_tokBal(bob), balB + expB + prinB);
        assertEq(_d(season, season.balanceHandle(alice.addr), alice), 0);
    }

    // ---- operator / lifecycle refusals ----

    function test_setupTwiceReverts() public {
        _setup(season);
        SetupArgs memory a = _args(season, C1, C2, T_1, T_2, T_3);
        vm.prank(op.addr);
        vm.expectRevert(SealedSeason.AlreadySetup.selector);
        season.setup(a.caps, a.thr, a.proof);
    }

    function test_setupByNonOperatorReverts() public {
        SetupArgs memory a = _args(season, C1, C2, T_1, T_2, T_3);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.NotOperator.selector);
        season.setup(a.caps, a.thr, a.proof);
    }

    function test_fundPoolByNonOperatorReverts() public {
        _setup(season);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.NotOperator.selector);
        season.fundPool();
    }

    function test_setupAfterStartReverts() public {
        SetupArgs memory a = _args(season, C1, C2, T_1, T_2, T_3);
        vm.warp(S);
        vm.prank(op.addr);
        vm.expectRevert(SealedSeason.OutsideWindow.selector);
        season.setup(a.caps, a.thr, a.proof);
    }

    function test_fundPoolAfterStartReverts() public {
        _setup(season);
        token.mint(op.addr, POOL);
        vm.warp(S);
        vm.prank(op.addr);
        vm.expectRevert(SealedSeason.OutsideWindow.selector);
        season.fundPool();
    }

    function test_fundPoolTwiceReverts() public {
        _ready(season);
        vm.prank(op.addr);
        vm.expectRevert(SealedSeason.AlreadyFunded.selector);
        season.fundPool();
    }

    function test_fundPoolBeforeSetupReverts() public {
        vm.prank(op.addr);
        vm.expectRevert(SealedSeason.NotSetup.selector);
        season.fundPool();
    }

    function test_depositBeforeSetupReverts() public {
        vm.warp(S);
        (externalEuint64 h, bytes memory p) = encryptUint64(10, address(season), alice.addr);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.NotReady.selector);
        season.deposit(h, p);
    }

    function test_depositBeforeFundReverts() public {
        _setup(season);
        vm.warp(S);
        (externalEuint64 h, bytes memory p) = encryptUint64(10, address(season), alice.addr);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.NotReady.selector);
        season.deposit(h, p);
    }

    function test_depositBeforeStartReverts() public {
        _ready(season);
        (externalEuint64 h, bytes memory p) = encryptUint64(10, address(season), alice.addr);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.OutsideWindow.selector);
        season.deposit(h, p);
    }

    function test_depositAfterEndReverts() public {
        _ready(season);
        (externalEuint64 h, bytes memory p) = encryptUint64(10, address(season), alice.addr);
        vm.warp(E);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.OutsideWindow.selector);
        season.deposit(h, p);
    }

    function test_refreshTwiceInSameEpochReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 10e6);
        _refresh(season, alice);
        vm.warp(S + 1 hours);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.AlreadyRefreshed.selector);
        season.refreshTier();
        // next epoch is fine
        vm.warp(S + 1 days);
        _refresh(season, alice);
        assertEq(season.checkins(alice.addr), 2);
    }

    function test_refreshByNonParticipantReverts() public {
        _ready(season);
        vm.warp(S);
        vm.prank(stranger.addr);
        vm.expectRevert(SealedSeason.NotParticipant.selector);
        season.refreshTier();
    }

    function test_finalizeBeforeEndReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 10e6);
        address[] memory us = new address[](1);
        us[0] = alice.addr;
        vm.expectRevert(SealedSeason.NotEnded.selector);
        season.finalize(us);
    }

    function test_requestRevealBeforeAllFinalizedReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 10e6);
        _dep(season, bob, 10e6);
        vm.warp(E);
        address[] memory us = new address[](1);
        us[0] = alice.addr;
        season.finalize(us);
        vm.expectRevert(SealedSeason.NotAllFinalized.selector);
        season.requestReveal();
    }

    function test_requestRevealTwiceReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 10e6);
        _prepReveal(season);
        vm.expectRevert(SealedSeason.AlreadyRequested.selector);
        season.requestReveal();
    }

    function test_submitRevealBeforeRequestReverts() public {
        _ready(season);
        vm.warp(E);
        vm.expectRevert(SealedSeason.NotRequested.selector);
        season.submitReveal("", "");
    }

    function test_submitRevealTwiceReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 10e6);
        (bytes memory clear, bytes memory proof) = _prepReveal(season);
        season.submitReveal(clear, proof);
        vm.expectRevert(SealedSeason.AlreadyRevealed.selector);
        season.submitReveal(clear, proof);
    }

    function test_submitRevealBadProofReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 10e6);
        (bytes memory clear, bytes memory proof) = _prepReveal(season);
        proof[proof.length - 1] = bytes1(uint8(proof[proof.length - 1]) ^ 0x01);
        vm.expectRevert();
        season.submitReveal(clear, proof);
        assertFalse(season.revealed());
    }

    function test_submitRevealTamperedCleartextsReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 10e6);
        (bytes memory clear, bytes memory proof) = _prepReveal(season);
        // flip the lowest bit of the last cleartext (funded)
        clear[clear.length - 1] = bytes1(uint8(clear[clear.length - 1]) ^ 0x01);
        vm.expectRevert();
        season.submitReveal(clear, proof);
        assertFalse(season.revealed());
    }

    function test_claimBeforeRevealReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 10e6);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.NotRevealed.selector);
        season.claim();
    }

    function test_claimTwiceReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 10e6);
        _reveal(season);
        _claim(season, alice);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.AlreadyClaimed.selector);
        season.claim();
    }

    function test_claimByNonParticipantReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 10e6);
        _reveal(season);
        vm.prank(stranger.addr);
        vm.expectRevert(SealedSeason.NotParticipant.selector);
        season.claim();
    }

    function test_finalizeSkipsNonParticipantsAndIsIdempotent() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 10e6);
        _dep(season, bob, 10e6);
        vm.warp(E);
        address[] memory us = new address[](5);
        us[0] = alice.addr;
        us[1] = alice.addr;
        us[2] = stranger.addr;
        us[3] = bob.addr;
        us[4] = alice.addr;
        season.finalize(us);
        assertEq(season.finalizedCount(), 2);
        assertFalse(season.finalized(stranger.addr));
        season.finalize(us);
        assertEq(season.finalizedCount(), 2);
        assertEq(season.finalizedCount(), season.participantCount());
        season.requestReveal();
    }

    // ---- confidentiality (ACL) ----

    function test_operatorCannotDecryptWeights() public {
        _ready(season);
        for (uint256 i; i < 3; ++i) {
            euint64 w = season.weightHandle(i);
            assertTrue(_allowed(w, address(season)));
            assertFalse(_allowed(w, op.addr));
            vm.expectRevert();
            this.tryDecrypt64(w, address(season), op.key);
        }
    }

    function test_operatorHasNoAclOnSealedParametersBeforeReveal() public {
        _ready(season);
        bytes32[] memory hs = season.revealHandles();
        // index 9 (funded) is excluded: the token grants the funder access to the transferred amount
        for (uint256 i; i < 9; ++i) {
            assertFalse(ICleartextACL(ACL_ADDRESS).isAllowed(hs[i], op.addr));
            assertFalse(ICleartextACL(ACL_ADDRESS).isAllowed(hs[i], alice.addr));
        }
    }

    function test_strangerCannotDecryptTierOrPoints() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6);
        vm.warp(S + 1 hours);
        _refresh(season, alice);
        vm.warp(E);
        _finalizeAll(season);

        assertFalse(_allowed8(season.tierHandle(alice.addr), stranger.addr));
        assertFalse(_allowed(season.pointsHandle(alice.addr), stranger.addr));
        assertFalse(_allowed(season.balanceHandle(alice.addr), stranger.addr));
        assertFalse(_allowed(season.accHandle(alice.addr), stranger.addr));
        assertFalse(_allowed8(season.tierHandle(alice.addr), bob.addr));
        euint8 tier = season.tierHandle(alice.addr);
        euint64 pts = season.pointsHandle(alice.addr);
        vm.expectRevert();
        this.tryDecrypt8(tier, address(season), stranger.key);
        vm.expectRevert();
        this.tryDecrypt64(pts, address(season), stranger.key);
    }

    function test_userCannotDecryptPoints() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6);
        vm.warp(S + 1 hours);
        _refresh(season, alice);
        vm.warp(E);
        _finalizeAll(season);
        euint64 p = season.pointsHandle(alice.addr);
        assertTrue(_allowed(p, address(season)));
        assertFalse(_allowed(p, alice.addr));
        assertFalse(_allowed(p, op.addr));
        vm.expectRevert();
        this.tryDecrypt64(p, address(season), alice.key);
    }

    function test_userCanDecryptOwnBalAccTierAndAclSurvivesUpdates() public {
        FixedWeightSeason s = _newFixed(1000, 1_000_000, [uint64(3), 5, 2]);
        _approve(s);
        _ready(s);
        vm.warp(S);
        _dep(s, alice, 100);
        vm.warp(S + 500);
        _refresh(s, alice);
        // tier = number of thresholds P reaches: P = 3 * 50_000 + 5 + 2 = 150_007 vs (1e14, 5e14, 1e15) -> 0
        assertEq(decrypt(s.tierHandle(alice.addr), address(s), alice.key), 0);
        assertEq(_d(s, s.balanceHandle(alice.addr), alice), 100);
        assertEq(_d(s, s.accHandle(alice.addr), alice), 50_000);

        vm.warp(S + 1500);
        _dep(s, alice, 50);
        _wd(s, alice, 30);
        _refresh(s, alice);
        assertEq(_d(s, s.balanceHandle(alice.addr), alice), 120);
        assertEq(_d(s, s.accHandle(alice.addr), alice), 150_000);
        assertTrue(_allowed(s.balanceHandle(alice.addr), alice.addr));
        assertTrue(_allowed(s.accHandle(alice.addr), alice.addr));
        assertTrue(_allowed8(s.tierHandle(alice.addr), alice.addr));
        assertTrue(_allowed(s.balanceHandle(alice.addr), address(s)));
        assertFalse(_allowed(s.balanceHandle(alice.addr), bob.addr));
    }

    // ---- economics edge cases ----

    function test_flashDepositEarnsNothing() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 500e6);
        _wd(season, alice, 500e6);
        assertEq(_d(season, season.accHandle(alice.addr), alice), 0);
        _dep(season, bob, 100e6);
        vm.warp(E);
        _finalizeAll(season);
        assertEq(_d(season, season.accHandle(alice.addr), alice), 0);
        assertFalse(season.held(alice.addr));
        _reveal(season);
        _claim(season, alice);
        _claim(season, bob);
        assertEq(_d(season, season.rewardHandle(alice.addr), alice), 0);
        assertEq(_d(season, season.rewardHandle(bob.addr), bob), POOL); // sole earner takes the pool
        assertEq(_tokBal(alice), 1_000e6);
    }

    function test_overWithdrawClampsToBalance() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6);
        vm.warp(S + 1 hours);
        _wd(season, alice, 500e6);
        assertEq(_d(season, season.balanceHandle(alice.addr), alice), 0);
        assertEq(_tokBal(alice), 1_000e6);
        assertFalse(season.held(alice.addr));
    }

    function test_weightsInRangeAfterRevealRealRand() public {
        for (uint256 n; n < 6; ++n) {
            SealedSeason s = _newSeason();
            _setup(s);
            _approve(s);
            _fund(s);
            vm.warp(E);
            s.requestReveal();
            (Plaintexts memory p, bytes memory proof) = decryptPublicWithSignatures(s.revealHandles());
            s.submitReveal(p.abiEncoded(), proof);
            for (uint256 i; i < 3; ++i) {
                assertGe(s.revealedWeights(i), s.base(i));
                assertLt(s.revealedWeights(i), uint256(s.base(i)) + (uint256(1) << s.k(i)));
                assertEq(s.revealedWeights(i), p.uint64At(i));
            }
            assertEq(s.revealedCaps(0), C1);
            assertEq(s.revealedCaps(1), C2);
            assertEq(s.revealedThresholds(2), T_3);
            vm.warp(T0);
        }
    }

    function test_rewardsSumToPool() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 333e6);
        _dep(season, bob, 211e6);
        _dep(season, carol, 97e6);
        vm.warp(S + 12 hours);
        _refresh(season, alice);
        _refresh(season, bob);
        vm.warp(S + 1 days + 12 hours);
        _refresh(season, alice);
        _refresh(season, carol);
        _reveal(season);
        assertTrue(season.rewardsEnabled());
        _claim(season, alice);
        _claim(season, bob);
        _claim(season, carol);
        uint256 sum = uint256(_d(season, season.rewardHandle(alice.addr), alice))
            + _d(season, season.rewardHandle(bob.addr), bob) + _d(season, season.rewardHandle(carol.addr), carol);
        assertLe(sum, POOL);
        assertLt(POOL - sum, season.participantCount());
    }

    function test_fundingShortfallPaysPrincipalOnly() public {
        _setup(season);
        token.mint(op.addr, POOL - 1); // short by one base unit: the token moves 0
        vm.prank(op.addr);
        season.fundPool();
        vm.warp(S);
        _dep(season, alice, 100e6);
        vm.warp(S + 12 hours);
        _refresh(season, alice);
        _reveal(season);
        assertEq(season.fundedClear(), 0);
        assertFalse(season.rewardsEnabled());
        _claim(season, alice);
        assertEq(_d(season, season.rewardHandle(alice.addr), alice), 0);
        assertEq(_tokBal(alice), 1_000e6);
    }

    function test_zeroTotalGivesNoRewardAndReturnsPrincipal() public {
        // caps 0: f1 = f2 = 0. A zero withdraw clears held, so P = 0 for the only participant.
        _setup(season, 0, 0, T_1, T_2, T_3);
        _fund(season);
        vm.warp(S);
        _dep(season, alice, 100e6);
        _wd(season, alice, 0);
        _reveal(season);
        assertEq(season.totalClear(), 0);
        assertFalse(season.rewardsEnabled());
        _claim(season, alice);
        assertEq(_d(season, season.rewardHandle(alice.addr), alice), 0);
        assertEq(_tokBal(alice), 1_000e6);
    }

    // ---- amendment 1: capital gate, caps, participant bound, rescue ----

    /// @dev Refresh once per epoch, at the start of each epoch.
    function _refreshEveryEpoch(SealedSeason s, Account memory a) internal {
        for (uint256 e; e < N; ++e) {
            vm.warp(S + e * L);
            _refresh(s, a);
        }
    }

    function test_zeroCapitalEarnsNothing() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 0);
        _dep(season, bob, 100e6);
        _refreshEveryEpoch(season, alice);
        for (uint256 e; e < N; ++e) {
            vm.warp(S + e * L);
            _refresh(season, bob);
        }
        assertEq(season.checkins(alice.addr), N);
        assertTrue(season.held(alice.addr));
        _reveal(season);
        assertEq(_d(season, season.accHandle(alice.addr), alice), 0);
        // alice's final P is 0, so the total is bob's points alone and alice's reward is 0
        assertEq(season.totalClear(), _expectedP(season, bob));
        assertGt(season.totalClear(), 0);
        _claim(season, alice);
        _claim(season, bob);
        assertEq(_d(season, season.rewardHandle(alice.addr), alice), 0);
        assertEq(_d(season, season.rewardHandle(bob.addr), bob), POOL);
        assertEq(_tokBal(alice), 1_000e6);
    }

    function test_zeroCapitalAloneGivesZeroTotal() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 0);
        _refreshEveryEpoch(season, alice);
        _reveal(season);
        assertEq(season.totalClear(), 0);
        assertFalse(season.rewardsEnabled());
    }

    function test_dustBelowMinAccEarnsNoCheckinOrHeld() public {
        SealedSeason s = _newSeasonWith(1e9, MAX_C1, MAX_P);
        _approve(s);
        _ready(s);
        vm.warp(S);
        _dep(s, alice, 100); // acc = 100 * 432,000 s = 4.32e7 < 1e9
        _dep(s, bob, 10e6);
        _refreshEveryEpoch(s, alice);
        for (uint256 e; e < N; ++e) {
            vm.warp(S + e * L);
            _refresh(s, bob);
        }
        _reveal(s);
        uint256 accA = _d(s, s.accHandle(alice.addr), alice);
        uint256 accB = _d(s, s.accHandle(bob.addr), bob);
        assertEq(accA, 100 * uint256(N * L));
        assertLt(accA, 1e9);
        assertGe(accB, 1e9);
        // alice keeps only w1 * acc: no check-in term and no held term
        uint256 pA = uint256(s.revealedWeights(0)) * accA;
        uint256 pB = uint256(s.revealedWeights(0)) * accB + uint256(s.revealedWeights(1)) * C2 + s.revealedWeights(2);
        assertEq(s.totalClear(), pA + pB);
        assertEq(_expectedP(s, alice), pA);
    }

    function test_c1ClampedToMaxC1() public {
        SealedSeason s = _newSeasonWith(MIN_ACC, 1e12, MAX_P);
        _approve(s);
        _setup(s, 1e14, C2, T_1, T_2, T_3); // operator asks for c1 = 1e14 > maxC1
        _fund(s);
        vm.warp(E);
        s.requestReveal();
        (Plaintexts memory p, bytes memory proof) = decryptPublicWithSignatures(s.revealHandles());
        s.submitReveal(p.abiEncoded(), proof);
        assertEq(s.revealedCaps(0), 1e12);
        assertEq(s.revealedCaps(1), C2);
    }

    function test_constructorRejectsUnsafeBound() public {
        // perUserMax = 11 * 1e18 + 11 * 5 + 11 = 1.1e19 < 2^64 (1.84e19): one participant fits, two do not
        vm.prank(op.addr);
        SealedSeason ok = new SealedSeason(
            address(token), S, E, L, POOL, [uint64(4), 4, 4], [uint8(3), 3, 3], MIN_ACC, 1e18, 1
        );
        assertEq(ok.maxParticipants(), 1);
        assertEq(ok.maxC1(), 1e18);
        assertEq(ok.minAcc(), MIN_ACC);

        vm.prank(op.addr);
        vm.expectRevert(SealedSeason.BadConfig.selector);
        new SealedSeason(address(token), S, E, L, POOL, [uint64(4), 4, 4], [uint8(3), 3, 3], MIN_ACC, 1e18, 2);

        // the SPEC's old example c1 = 4.3e17 is accepted for 2 users; 4 users overflow and are rejected
        vm.prank(op.addr);
        vm.expectRevert(SealedSeason.BadConfig.selector);
        new SealedSeason(address(token), S, E, L, POOL, [uint64(4), 4, 4], [uint8(3), 3, 3], MIN_ACC, 4.3e17, 4);

        vm.prank(op.addr);
        vm.expectRevert(SealedSeason.BadConfig.selector);
        new SealedSeason(address(token), S, E, L, POOL, [uint64(4), 4, 4], [uint8(3), 3, 3], MIN_ACC, 1e14, 0);
    }

    function test_constructorRejectsZeroMinAcc() public {
        vm.prank(op.addr);
        vm.expectRevert(SealedSeason.BadConfig.selector);
        new SealedSeason(address(token), S, E, L, POOL, [uint64(4), 4, 4], [uint8(3), 3, 3], 0, 1e18, 1);
    }

    function test_constructorRejectsBaseOverflow() public {
        vm.prank(op.addr);
        vm.expectRevert(SealedSeason.BadConfig.selector);
        new SealedSeason(
            address(token), S, E, L, POOL, [type(uint64).max - 3, 4, 4], [uint8(3), 3, 3], MIN_ACC, 0, 1
        );
    }

    function test_maxParticipantsEnforced() public {
        SealedSeason s = _newSeasonWith(MIN_ACC, MAX_C1, 2);
        _approve(s);
        _ready(s);
        vm.warp(S);
        _dep(s, alice, 10e6);
        _dep(s, bob, 10e6);
        (externalEuint64 h, bytes memory p) = encryptUint64(10e6, address(s), carol.addr);
        vm.prank(carol.addr);
        vm.expectRevert(SealedSeason.ParticipantCapReached.selector);
        s.deposit(h, p);
        assertEq(s.participantCount(), 2);
        _dep(s, alice, 1e6); // existing participants can still top up
        assertEq(s.participantCount(), 2);
    }

    function test_emergencyWithdrawBeforeDelayReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6);
        vm.warp(E + 7 days - 1);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.RescueNotOpen.selector);
        season.emergencyWithdraw();
    }

    function test_emergencyWithdrawByNonParticipantReverts() public {
        _ready(season);
        vm.warp(E + 7 days);
        vm.prank(stranger.addr);
        vm.expectRevert(SealedSeason.NotParticipant.selector);
        season.emergencyWithdraw();
    }

    function test_emergencyWithdrawAfterRevealReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6);
        _reveal(season);
        vm.warp(E + 7 days);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.AlreadyRevealed.selector);
        season.emergencyWithdraw();
    }

    function test_emergencyWithdrawReturnsPrincipalOnlyOnceAndBlocksClaim() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6);
        _dep(season, bob, 100e6);
        vm.warp(S + 12 hours);
        _refresh(season, alice);
        assertEq(_tokBal(alice), 900e6);

        vm.warp(E + 7 days);
        vm.prank(alice.addr);
        season.emergencyWithdraw();
        assertTrue(season.claimed(alice.addr));
        assertEq(_tokBal(alice), 1_000e6); // principal only, no reward
        assertEq(_d(season, season.balanceHandle(alice.addr), alice), 0);

        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.AlreadyClaimed.selector);
        season.emergencyWithdraw();

        // the reveal can still happen later; alice cannot claim on top of her rescue
        _finalizeAll(season);
        season.requestReveal();
        (Plaintexts memory pt, bytes memory proof) = decryptPublicWithSignatures(season.revealHandles());
        season.submitReveal(pt.abiEncoded(), proof);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.AlreadyClaimed.selector);
        season.claim();
        assertEq(_tokBal(alice), 1_000e6);
    }

    // ---- weight-probing: indistinguishability and monotone transcripts ----

    /// Parameters (epochLen 1000 s, 5 epochs, pool 1_000_000, caps c1 = 1e9 never binds, c2 = 3,
    /// thresholds 30_000 / 65_000 / 103_000). Weights W = (3,500,2) and W' = (4,500,2) differ only in w1. The
    /// attacker deposits 10 at start and refreshes mid-epoch, so acc = 5000, 15000, ..., 45000 and
    /// P = w1*acc + 500*min(3,e+1) + 2 at refresh e = 0..4:
    ///   W : 15502  46002  76502  106502 136502
    ///   W': 20502  61002  101502 141502 181502
    /// No threshold lies inside [P, P'] of any epoch (30_000, 65_000, 103_000 fall in the gaps), so the tiers are
    /// 0,1,2,3,3 under both. Honest bob deposits 30 at epoch 2 and never refreshes. Final points: attacker
    /// 151502 (W) / 201502 (W'), bob 270002 / 360002, so the attacker's share, and payout, depend on w1.
    function _runAttacker(FixedWeightSeason s, uint8[5] memory tiers) internal returns (uint64 payout) {
        _approve(s);
        _setup(s, 1e9, 3, 30_000, 65_000, 103_000);
        _fund(s);
        for (uint256 e; e < 5; ++e) {
            vm.warp(S + e * 1000);
            if (e == 0) _dep(s, alice, 10);
            if (e == 2) _dep(s, bob, 30);
            vm.warp(S + e * 1000 + 500);
            _refresh(s, alice);
            tiers[e] = decrypt(s.tierHandle(alice.addr), address(s), alice.key);
        }
        _reveal(s);
        _claim(s, alice);
        payout = _d(s, s.rewardHandle(alice.addr), alice);
    }

    function test_indistinguishableWeights() public {
        FixedWeightSeason a = _newFixed(1000, 1_000_000, [uint64(3), 500, 2]);
        FixedWeightSeason b = _newFixed(1000, 1_000_000, [uint64(4), 500, 2]);
        uint8[5] memory ta;
        uint8[5] memory tb;
        uint64 payA = _runAttacker(a, ta);
        vm.warp(T0);
        uint64 payB = _runAttacker(b, tb);
        for (uint256 e; e < 5; ++e) {
            assertEq(ta[e], tb[e]);
        }
        assertEq(ta[0], 0);
        assertEq(ta[1], 1);
        assertEq(ta[2], 2);
        assertEq(ta[3], 3);
        assertEq(ta[4], 3);
        assertNotEq(payA, payB);
        assertEq(a.revealedWeights(0), 3);
        assertEq(b.revealedWeights(0), 4);
    }

    function testFuzz_transcriptMonotone(uint16[5] memory dep, uint16[5] memory wdr) public {
        FixedWeightSeason s = _newFixed(1000, 1_000_000, [uint64(3), 5, 2]);
        _approve(s);
        _setup(s, 1e9, 3, 10_000, 1_000_000, 10_000_000);
        _fund(s);
        uint8 prev;
        bool prevHeld = true;
        uint256 drops;
        for (uint256 e; e < 5; ++e) {
            vm.warp(S + e * 1000 + 500);
            uint64 d = e == 0 ? uint64(bound(dep[0], 1, 1000)) : uint64(dep[e] % 1000);
            if (d > 0) _dep(s, alice, d);
            uint64 w = uint64(wdr[e] % 1100);
            if (w > 0) _wd(s, alice, w);
            _refresh(s, alice);
            uint8 t = decrypt(s.tierHandle(alice.addr), address(s), alice.key);
            bool h = s.held(alice.addr);
            if (t < prev) {
                assertTrue(prevHeld && !h, "tier fell without a held flip");
                ++drops;
            }
            prev = t;
            prevHeld = h;
        }
        assertLe(drops, 1);
    }
}
