// SPDX-License-Identifier: BSD-3-Clause-Clear
pragma solidity ^0.8.27;

import {console2} from "forge-std/console2.sol";
import {stdMath} from "forge-std/StdMath.sol";
import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {EncryptedInput} from "@fhevm/forge/LibEncryptedInput.sol";
import {Plaintexts} from "@fhevm/forge/LibPlaintexts.sol";
import {ICleartextACL, ACL_ADDRESS} from "@fhevm/forge/_host/ForgeFhevmDeploy.sol";
import {euint8, euint64, externalEuint64} from "encrypted-types/EncryptedTypes.sol";
import {SealedSeason} from "../contracts/SealedSeason.sol";
import {MockCUSDC} from "./mocks/MockCUSDC.sol";
import {FixedWeightSeason} from "./mocks/FixedWeightSeason.sol";
import {DrawWeightsSeason} from "./mocks/DrawWeightsSeason.sol";

/// @dev Shared fixture. Default season: 4 daily epochs, pool 1000 cUSDC (6 decimals), weights from the real
/// randEuint64 mock. maxAcc, maxParticipants and thresholds are the public preset's (thresholds in points).
abstract contract SealedSeasonHarness is TestFhevm {
    uint64 constant T0 = 1_000_000;
    uint64 constant S = T0 + 10_000;
    uint64 constant L = 1 days;
    uint64 constant N = 4;
    uint64 constant E = S + N * L;
    uint64 constant POOL = 1_000e6;
    uint48 constant UNTIL = type(uint48).max;
    uint64 constant T_1 = 5e12;
    uint64 constant T_2 = 6e13;
    uint64 constant T_3 = 2.4e14;
    uint64 constant MAX_ACC = 1.6e16;
    uint32 constant MAX_P = 500;

    MockCUSDC token;
    SealedSeason season;
    Account op;
    Account alice;
    Account bob;
    Account carol;
    Account stranger;

    struct SetupArgs {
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
        s = _newSeasonWith(MAX_ACC, MAX_P);
    }

    function _newSeasonWith(uint64 maxAcc, uint32 maxP) internal returns (SealedSeason s) {
        vm.prank(op.addr);
        s = new SealedSeason(address(token), S, E, L, POOL, maxAcc, maxP);
    }

    function _newFixed(uint64 epochLen, uint64 pool, uint64[2] memory w) internal returns (FixedWeightSeason s) {
        vm.prank(op.addr);
        s = new FixedWeightSeason(address(token), S, S + N * epochLen, epochLen, pool, w, MAX_ACC, MAX_P);
    }

    function _approve(SealedSeason s) internal {
        Account[4] memory us = [op, alice, bob, carol];
        for (uint256 i; i < 4; ++i) {
            vm.prank(us[i].addr);
            token.setOperator(address(s), UNTIL);
        }
    }

    function _args(SealedSeason s, uint64 t1, uint64 t2, uint64 t3) internal returns (SetupArgs memory a) {
        EncryptedInput memory e = encryptValues(tvUint64(t1), tvUint64(t2), tvUint64(t3), address(s), op.addr);
        a.thr = [e.externalEuint64At(0), e.externalEuint64At(1), e.externalEuint64At(2)];
        a.proof = e.inputProof();
    }

    function _setup(SealedSeason s, uint64 t1, uint64 t2, uint64 t3) internal {
        SetupArgs memory a = _args(s, t1, t2, t3);
        vm.prank(op.addr);
        s.setup(a.thr, a.proof);
    }

    function _setup(SealedSeason s) internal {
        _setup(s, T_1, T_2, T_3);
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

    function _enc(SealedSeason s, Account memory a, uint64 amt, uint64 lockReq)
        internal
        returns (externalEuint64 h, externalEuint64 l, bytes memory p)
    {
        EncryptedInput memory e = encryptValues(tvUint64(amt), tvUint64(lockReq), address(s), a.addr);
        return (e.externalEuint64At(0), e.externalEuint64At(1), e.inputProof());
    }

    function _dep(SealedSeason s, Account memory a, uint64 amt, uint64 lockReq) internal {
        (externalEuint64 h, externalEuint64 l, bytes memory p) = _enc(s, a, amt, lockReq);
        vm.prank(a.addr);
        s.deposit(h, l, p);
    }

    /// @dev All flexible.
    function _dep(SealedSeason s, Account memory a, uint64 amt) internal {
        _dep(s, a, amt, 0);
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

    function _flex(SealedSeason s, Account memory a) internal returns (uint64) {
        return _d(s, s.flexHandle(a.addr), a);
    }

    function _locked(SealedSeason s, Account memory a) internal returns (uint64) {
        return _d(s, s.lockedHandle(a.addr), a);
    }

    function _accF(SealedSeason s, Account memory a) internal returns (uint64) {
        return _d(s, s.accFHandle(a.addr), a);
    }

    function _accL(SealedSeason s, Account memory a) internal returns (uint64) {
        return _d(s, s.accLHandle(a.addr), a);
    }

    function _reward(SealedSeason s, Account memory a) internal returns (uint64) {
        return _d(s, s.rewardHandle(a.addr), a);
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

    /// @dev The formula in plain Solidity: wF * (min(accF, maxAcc) >> 10) + wL * (min(accL, maxAcc) >> 10).
    function _formula(uint256 wF, uint256 wL, uint256 accF, uint256 accL, uint256 maxAcc)
        internal
        pure
        returns (uint256)
    {
        uint256 f = accF < maxAcc ? accF : maxAcc;
        uint256 l = accL < maxAcc ? accL : maxAcc;
        return wF * (f >> 10) + wL * (l >> 10);
    }

    /// @dev Points recomputed from the revealed weights and the user's decrypted acc.
    function _expectedP(SealedSeason s, Account memory a) internal returns (uint256) {
        return _formula(s.revealedWeights(0), s.revealedWeights(1), _accF(s, a), _accL(s, a), s.maxAcc());
    }
}

contract SealedSeasonTest is SealedSeasonHarness {
    // ---- happy path ----

    function test_happyPath_realWeights_rewardsMatchFormula() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 300e6, 100e6);
        vm.warp(S + 12 hours);
        _refresh(season, alice);
        vm.warp(S + 1 days);
        _dep(season, bob, 100e6);
        vm.warp(S + 1 days + 12 hours);
        _refresh(season, alice);
        _refresh(season, bob);
        vm.warp(S + 3 days + 12 hours);
        _refresh(season, alice);

        _reveal(season);
        assertTrue(season.revealed());
        assertTrue(season.rewardsEnabled());
        assertEq(season.fundedClear(), POOL);

        assertEq(_accF(season, alice), 200e6 * uint256(4 days));
        assertEq(_accL(season, alice), 100e6 * uint256(4 days));
        assertEq(_accF(season, bob), 100e6 * uint256(3 days));
        assertEq(_accL(season, bob), 0);

        uint256 pA = _expectedP(season, alice);
        uint256 pB = _expectedP(season, bob);
        assertGt(pA, 0);
        assertGt(pB, 0);
        assertEq(pA + pB, season.totalClear());

        uint64 balA = _tokBal(alice);
        uint64 balB = _tokBal(bob);

        _claim(season, alice);
        _claim(season, bob);

        uint256 expA = pA * POOL / season.totalClear();
        uint256 expB = pB * POOL / season.totalClear();
        assertEq(_reward(season, alice), expA);
        assertEq(_reward(season, bob), expB);
        assertEq(_tokBal(alice), balA + expA + 300e6);
        assertEq(_tokBal(bob), balB + expB + 100e6);
        assertEq(_flex(season, alice), 0);
        assertEq(_locked(season, alice), 0);
    }

    // ---- the sealed weights change payouts at real scale ----

    /// @dev 4-day season, 100 cUSDC each, alice 75/25 flexible/locked and bob 25/75.
    function _realScale(uint64 wF, uint64 wL) internal returns (uint64 rA, uint64 rB) {
        vm.warp(T0);
        FixedWeightSeason s = _newFixed(L, 50e6, [wF, wL]);
        _approve(s);
        _ready(s);
        vm.warp(S);
        _dep(s, alice, 100e6, 25e6);
        _dep(s, bob, 100e6, 75e6);
        _reveal(s);
        _claim(s, alice);
        _claim(s, bob);
        rA = _reward(s, alice);
        rB = _reward(s, bob);
    }

    /// @dev The floor of the pro-rata share of the 50 cUSDC pool.
    function _share(uint256 p, uint256 other) internal pure returns (uint256) {
        return p * 50e6 / (p + other);
    }

    function test_realScale_weightsChangePayoutByMoreThanFivePercent() public {
        (uint64 a1, uint64 b1) = _realScale(600, 500);
        (uint64 a2, uint64 b2) = _realScale(300, 1200);
        uint256 diffA = stdMath.delta(a1, a2) * 10_000 / a1;
        uint256 diffB = stdMath.delta(b1, b2) * 10_000 / b1;
        console2.log("alice reward, weights (600,500) and (300,1200):", a1, a2);
        console2.log("bob reward, weights (600,500) and (300,1200):", b1, b2);
        console2.log("relative difference in basis points, alice and bob:", diffA, diffB);
        assertGt(diffA, 500, "alice payout barely moved");
        assertGt(diffB, 500, "bob payout barely moved");
        assertGt(a1, a2); // alice is mostly flexible, bob mostly locked
        assertLt(b1, b2);

        uint256 pA = _formula(600, 500, 75e6 * 4 days, 25e6 * 4 days, MAX_ACC);
        uint256 pB = _formula(600, 500, 25e6 * 4 days, 75e6 * 4 days, MAX_ACC);
        assertEq(a1, _share(pA, pB));
        assertEq(b1, _share(pB, pA));
        pA = _formula(300, 1200, 75e6 * 4 days, 25e6 * 4 days, MAX_ACC);
        pB = _formula(300, 1200, 25e6 * 4 days, 75e6 * 4 days, MAX_ACC);
        assertEq(a2, _share(pA, pB));
        assertEq(b2, _share(pB, pA));
    }

    // ---- accrual exactness ----

    function test_frequentTouchingMatchesUntouchedTwin() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 133e6 + 7, 33e6 + 1);
        _dep(season, bob, 133e6 + 7, 33e6 + 1);
        uint256 t = S;
        for (uint256 i; i < 150; ++i) {
            t += 1 + (i * 7919) % 13; // irregular gaps of 1..13 seconds
            vm.warp(t);
            if (i % 2 == 0) _dep(season, alice, 0);
            else _wd(season, alice, 0);
            if (i == 75) _refresh(season, alice);
        }
        _reveal(season);
        assertEq(_accF(season, alice), 100e6 * uint256(4 days) + 6 * uint256(4 days));
        assertEq(_accL(season, alice), (33e6 + 1) * uint256(4 days));
        assertEq(_accF(season, alice), _accF(season, bob));
        assertEq(_accL(season, alice), _accL(season, bob));
        assertEq(season.totalClear(), 2 * _expectedP(season, bob));
        _claim(season, alice);
        _claim(season, bob);
        assertEq(_reward(season, alice), _reward(season, bob));
    }

    /// forge-config: default.fuzz.runs = 48
    function testFuzz_touchedAccEqualsUntouchedTwin(uint16[6] memory gaps, uint32 amount, uint32 lockReq) public {
        _ready(season);
        vm.warp(S);
        uint64 amt = uint64(bound(amount, 1, 1_000e6));
        uint64 lockAmt = uint64(bound(lockReq, 0, amt));
        _dep(season, alice, amt, lockAmt);
        _dep(season, bob, amt, lockAmt);
        uint256 t = S;
        for (uint256 i; i < gaps.length; ++i) {
            t += bound(gaps[i], 1, 3 hours);
            vm.warp(t);
            _dep(season, alice, 0);
        }
        vm.warp(E);
        _finalizeAll(season);
        assertEq(_accF(season, alice), uint256(amt - lockAmt) * 4 days);
        assertEq(_accL(season, alice), uint256(lockAmt) * 4 days);
        assertEq(_accF(season, alice), _accF(season, bob));
        assertEq(_accL(season, alice), _accL(season, bob));
    }

    function test_sameBlockDepositWithdrawEarnsNothing() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 500e6);
        _wd(season, alice, 500e6);
        assertEq(_accF(season, alice), 0);
        _dep(season, bob, 100e6);
        _reveal(season);
        assertEq(_accF(season, alice), 0);
        assertEq(_accL(season, alice), 0);
        _claim(season, alice);
        _claim(season, bob);
        assertEq(_reward(season, alice), 0);
        assertEq(_reward(season, bob), POOL); // sole earner takes the pool
        assertEq(_tokBal(alice), 1_000e6);
    }

    /// @dev acc is exact to the second, and scoring floors to whole 1024-second units: nothing is rounded up.
    function test_shortHoldsAreNotRoundedUp() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6);
        _dep(season, carol, 1);
        vm.warp(S + 59);
        _wd(season, alice, 100e6);
        vm.warp(S + 1023);
        _wd(season, carol, 1); // 1 base unit for 1023 s is below one scoring unit
        _reveal(season);
        assertEq(_accF(season, alice), 100e6 * 59);
        assertEq(_accF(season, carol), 1023);
        assertEq(season.totalClear(), uint256(season.revealedWeights(0)) * ((100e6 * uint256(59)) >> 10));
        _claim(season, carol);
        assertEq(_reward(season, carol), 0);
    }

    // ---- split ----

    function test_lockedIsMinOfRequestAndReceived() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6, 500e6); // request above received
        assertEq(_flex(season, alice), 0);
        assertEq(_locked(season, alice), 100e6);
        _dep(season, bob, 100e6, 0);
        assertEq(_flex(season, bob), 100e6);
        assertEq(_locked(season, bob), 0);
        _dep(season, carol, 100e6, 30e6);
        assertEq(_flex(season, carol), 70e6);
        assertEq(_locked(season, carol), 30e6);
        _dep(season, carol, 10e6, type(uint64).max); // top up, all locked
        assertEq(_flex(season, carol), 70e6);
        assertEq(_locked(season, carol), 40e6);
        assertEq(_tokBal(carol), 890e6);
    }

    function test_shortWalletLocksNothing() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 2_000e6, 500e6); // wallet holds 1000: the token moves 0
        assertEq(_flex(season, alice), 0);
        assertEq(_locked(season, alice), 0);
        assertEq(_tokBal(alice), 1_000e6);
        _dep(season, alice, 100e6, 40e6);
        _dep(season, alice, 2_000e6, 500e6); // existing parts are untouched
        assertEq(_flex(season, alice), 60e6);
        assertEq(_locked(season, alice), 40e6);
    }

    function test_withdrawNeverTouchesLocked() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6, 40e6);
        vm.warp(S + 1 hours);
        _wd(season, alice, 500e6);
        assertEq(_flex(season, alice), 0);
        assertEq(_locked(season, alice), 40e6);
        assertEq(_tokBal(alice), 960e6);
        _wd(season, alice, 500e6);
        assertEq(_locked(season, alice), 40e6);
        assertEq(_tokBal(alice), 960e6);
        _dep(season, bob, 100e6, 100e6);
        _wd(season, bob, 100e6);
        assertEq(_locked(season, bob), 100e6);
        assertEq(_tokBal(bob), 900e6);
    }

    function test_claimReturnsBothParts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6, 40e6);
        _reveal(season);
        _claim(season, alice);
        assertEq(_reward(season, alice), POOL);
        assertEq(_tokBal(alice), 1_000e6 + POOL);
        assertEq(_flex(season, alice), 0);
        assertEq(_locked(season, alice), 0);
    }

    // ---- constructor bound and the maxAcc cap ----

    function _expectBadConfig(address t, uint64 s, uint64 e, uint64 len, uint64 pool, uint64 maxAcc, uint32 maxP)
        internal
    {
        vm.expectRevert(SealedSeason.BadConfig.selector);
        new SealedSeason(t, s, e, len, pool, maxAcc, maxP);
    }

    function test_constructorBound() public {
        SealedSeason ok = _newSeasonWith(MAX_ACC, 500); // the public preset
        assertEq(ok.maxAcc(), MAX_ACC);
        assertEq(ok.maxParticipants(), 500);
        assertEq(ok.numEpochs(), 4);
        assertLt(500 * uint256(767 + 1407) * (MAX_ACC >> 10), 2 ** 64);

        // largest maxAcc >> 10 that 500 participants allow, and the first one past 2^64
        uint256 unit = (2 ** 64 - 1) / (500 * uint256(2174));
        _newSeasonWith(uint64(((unit + 1) << 10) - 1), 500);
        _expectBadConfig(address(token), S, E, L, POOL, uint64((unit + 1) << 10), 500);
        // the same boundary on the participant side
        _newSeasonWith(MAX_ACC, 543);
        _expectBadConfig(address(token), S, E, L, POOL, MAX_ACC, 544);

        _newSeasonWith(1024, 1);
        _expectBadConfig(address(token), S, E, L, POOL, 1023, 1); // maxAcc >> 10 == 0
        _expectBadConfig(address(token), S, E, L, POOL, MAX_ACC, 0);
        _expectBadConfig(address(0), S, E, L, POOL, MAX_ACC, 1);
        _expectBadConfig(address(token), S, S, L, POOL, MAX_ACC, 1);
        _expectBadConfig(address(token), S, E, 0, POOL, MAX_ACC, 1);
        _expectBadConfig(address(token), S, E + 1, L, POOL, MAX_ACC, 1);
        _expectBadConfig(address(token), S, E, L, 0, MAX_ACC, 1);
    }

    function test_publicConstants() public view {
        assertEq(season.WF_BASE(), 256);
        assertEq(season.WF_RANGE(), 512);
        assertEq(season.WL_BASE(), 384);
        assertEq(season.WL_RANGE(), 1024);
        assertEq(season.ACC_SHIFT(), 10);
        assertEq(season.RESCUE_DELAY(), 7 days);
    }

    function test_largeDepositNotCappedAboveMaxAccCapped() public {
        _ready(season);
        token.mint(alice.addr, 10_000e6);
        token.mint(bob.addr, 100_000e6);
        vm.warp(S);
        _dep(season, alice, 10_000e6, 5_000e6); // 5000 cUSDC per part for 4 days
        _dep(season, bob, 100_000e6, 50_000e6); // 50,000 per part: above the cap of about 46,296
        _reveal(season);
        uint256 wF = season.revealedWeights(0);
        uint256 wL = season.revealedWeights(1);
        uint256 accA = 5_000e6 * uint256(4 days);
        uint256 accB = 50_000e6 * uint256(4 days);
        assertLt(accA, MAX_ACC);
        assertGt(accB, MAX_ACC);
        assertEq(_accF(season, bob), accB); // the raw acc is not capped, only the score
        uint256 pA = (wF + wL) * (accA >> 10);
        uint256 pB = (wF + wL) * (uint256(MAX_ACC) >> 10);
        assertEq(season.totalClear(), pA + pB);
    }

    /// @dev acc is balance x seconds in uint64. Wrapping reduces it mod 2^64, so it can only lower the user's own
    /// points, and the cap still applies. Needs more than 53 million cUSDC in one part for 4 days.
    function test_accWrapOnlyLowersOwnPoints() public {
        _ready(season);
        uint64 huge = 53_375_995_583_651; // just past 2^64 / 345,600 s
        token.mint(carol.addr, huge);
        vm.warp(S);
        _dep(season, carol, huge);
        _dep(season, alice, 100e6);
        _reveal(season);
        uint64 wrapped = uint64(uint256(huge) * 4 days);
        assertLt(wrapped, 1e6);
        assertEq(_accF(season, carol), wrapped);
        uint256 pA = _expectedP(season, alice);
        assertEq(season.totalClear(), pA + uint256(season.revealedWeights(0)) * (wrapped >> 10));
    }

    // ---- operator / lifecycle refusals ----

    function test_setupTwiceReverts() public {
        _setup(season);
        SetupArgs memory a = _args(season, T_1, T_2, T_3);
        vm.prank(op.addr);
        vm.expectRevert(SealedSeason.AlreadySetup.selector);
        season.setup(a.thr, a.proof);
    }

    function test_setupByNonOperatorReverts() public {
        SetupArgs memory a = _args(season, T_1, T_2, T_3);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.NotOperator.selector);
        season.setup(a.thr, a.proof);
    }

    function test_fundPoolByNonOperatorReverts() public {
        _setup(season);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.NotOperator.selector);
        season.fundPool();
    }

    function test_setupAfterStartReverts() public {
        SetupArgs memory a = _args(season, T_1, T_2, T_3);
        vm.warp(S);
        vm.prank(op.addr);
        vm.expectRevert(SealedSeason.OutsideWindow.selector);
        season.setup(a.thr, a.proof);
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

    function _expectDepositRevert(bytes4 sel) internal {
        (externalEuint64 h, externalEuint64 l, bytes memory p) = _enc(season, alice, 10, 0);
        vm.prank(alice.addr);
        vm.expectRevert(sel);
        season.deposit(h, l, p);
    }

    function test_depositBeforeSetupReverts() public {
        vm.warp(S);
        _expectDepositRevert(SealedSeason.NotReady.selector);
    }

    function test_depositBeforeFundReverts() public {
        _setup(season);
        vm.warp(S);
        _expectDepositRevert(SealedSeason.NotReady.selector);
    }

    function test_depositBeforeStartReverts() public {
        _ready(season);
        _expectDepositRevert(SealedSeason.OutsideWindow.selector);
    }

    function test_depositAfterEndReverts() public {
        _ready(season);
        vm.warp(E);
        _expectDepositRevert(SealedSeason.OutsideWindow.selector);
    }

    function test_withdrawAndRefreshAfterEndRevert() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 10e6);
        (externalEuint64 h, bytes memory p) = encryptUint64(10e6, address(season), alice.addr);
        vm.warp(E);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.OutsideWindow.selector);
        season.withdraw(h, p);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.OutsideWindow.selector);
        season.refreshTier();
    }

    function test_withdrawByNonParticipantReverts() public {
        _ready(season);
        vm.warp(S);
        (externalEuint64 h, bytes memory p) = encryptUint64(10, address(season), stranger.addr);
        vm.prank(stranger.addr);
        vm.expectRevert(SealedSeason.NotParticipant.selector);
        season.withdraw(h, p);
    }

    function test_refreshOncePerEpoch() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 10e6);
        _refresh(season, alice);
        assertEq(season.lastRefreshEpoch(alice.addr), 1);
        vm.warp(S + 1 days - 1);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.AlreadyRefreshed.selector);
        season.refreshTier();
        // next epoch is fine, once
        vm.warp(S + 1 days);
        _refresh(season, alice);
        assertEq(season.lastRefreshEpoch(alice.addr), 2);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.AlreadyRefreshed.selector);
        season.refreshTier();
    }

    function test_refreshByNonParticipantReverts() public {
        _ready(season);
        vm.warp(S);
        vm.prank(stranger.addr);
        vm.expectRevert(SealedSeason.NotParticipant.selector);
        season.refreshTier();
    }

    /// @dev Public preset thresholds, real random weights. Amounts chosen so each tier holds for every weight draw.
    function test_tiersZeroToThreeReachableAtPublicScale() public {
        _ready(season);
        token.mint(carol.addr, 2_000e6);
        Account memory dave = makeAccount("dave");
        token.mint(dave.addr, 3_000e6);
        vm.prank(dave.addr);
        token.setOperator(address(season), UNTIL);
        vm.warp(S);
        _dep(season, alice, 10e6);
        _dep(season, bob, 200e6);
        _dep(season, carol, 900e6);
        _dep(season, dave, 3_000e6, 3_000e6);
        vm.warp(S + 3 days + 23 hours);
        Account[4] memory us = [alice, bob, carol, dave];
        for (uint256 i; i < 4; ++i) {
            _refresh(season, us[i]);
            assertEq(decrypt(season.tierHandle(us[i].addr), address(season), us[i].key), i);
        }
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

    /// @dev Weights and points have no ACL for anyone outside the contract; thresholds none for user or stranger.
    function test_noAclOnSealedValuesBeforeReveal() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6, 50e6);
        vm.warp(S + 1 hours);
        _refresh(season, alice);
        vm.warp(E);
        _finalizeAll(season);

        address[4] memory who = [op.addr, alice.addr, bob.addr, stranger.addr];
        bytes32[] memory hs = season.revealHandles();
        assertEq(hs.length, 7);
        assertEq(hs[0], euint64.unwrap(season.weightHandle(0)));
        assertEq(hs[1], euint64.unwrap(season.weightHandle(1)));
        euint64 pts = season.pointsHandle(alice.addr);
        assertTrue(_allowed(pts, address(season)));
        for (uint256 j; j < 4; ++j) {
            // index 6 (funded) is excluded: the token grants the funder access to the transferred amount
            for (uint256 i; i < 6; ++i) {
                assertTrue(ICleartextACL(ACL_ADDRESS).isAllowed(hs[i], address(season)));
                assertFalse(ICleartextACL(ACL_ADDRESS).isAllowed(hs[i], who[j]));
            }
            assertFalse(_allowed(pts, who[j]));
        }
        for (uint256 i; i < 2; ++i) {
            euint64 w = season.weightHandle(i);
            vm.expectRevert();
            this.tryDecrypt64(w, address(season), op.key);
            vm.expectRevert();
            this.tryDecrypt64(w, address(season), stranger.key);
        }
        vm.expectRevert();
        this.tryDecrypt64(pts, address(season), alice.key);
    }

    function test_userCanDecryptOwnStateAndAclSurvivesUpdates() public {
        FixedWeightSeason s = _newFixed(1024, 1_000_000, [uint64(300), 500]);
        _approve(s);
        _ready(s);
        vm.warp(S);
        _dep(s, alice, 100, 40);
        vm.warp(S + 512);
        _refresh(s, alice);
        assertEq(decrypt(s.tierHandle(alice.addr), address(s), alice.key), 0);
        assertEq(_accF(s, alice), 60 * 512);
        assertEq(_accL(s, alice), 40 * 512);

        vm.warp(S + 1536);
        _dep(s, alice, 50, 10);
        _wd(s, alice, 30);
        _refresh(s, alice);
        assertEq(_flex(s, alice), 70);
        assertEq(_locked(s, alice), 50);
        assertEq(_accF(s, alice), 60 * 1536);
        assertEq(_accL(s, alice), 40 * 1536);

        euint64[4] memory hs =
            [s.flexHandle(alice.addr), s.lockedHandle(alice.addr), s.accFHandle(alice.addr), s.accLHandle(alice.addr)];
        for (uint256 i; i < 4; ++i) {
            assertTrue(_allowed(hs[i], alice.addr));
            assertTrue(_allowed(hs[i], address(s)));
            assertFalse(_allowed(hs[i], bob.addr));
            assertFalse(_allowed(hs[i], stranger.addr));
            assertFalse(_allowed(hs[i], op.addr));
        }
        euint8 tier = s.tierHandle(alice.addr);
        assertTrue(_allowed8(tier, alice.addr));
        assertFalse(_allowed8(tier, stranger.addr));
        assertFalse(_allowed8(tier, op.addr));
        vm.expectRevert();
        this.tryDecrypt8(tier, address(s), stranger.key);

        _reveal(s);
        _claim(s, alice);
        assertTrue(_allowed(s.rewardHandle(alice.addr), alice.addr));
        assertFalse(_allowed(s.rewardHandle(alice.addr), stranger.addr));
    }

    // ---- economics edge cases ----

    function test_weightsInRangeAfterRevealRealRand() public {
        uint256[] memory seen = new uint256[](8);
        bool varied;
        for (uint256 n; n < 8; ++n) {
            SealedSeason s = _newSeason();
            _setup(s);
            _approve(s);
            _fund(s);
            vm.warp(E);
            s.requestReveal();
            (Plaintexts memory p, bytes memory proof) = decryptPublicWithSignatures(s.revealHandles());
            s.submitReveal(p.abiEncoded(), proof);
            assertGe(s.revealedWeights(0), 256);
            assertLt(s.revealedWeights(0), 768);
            assertGe(s.revealedWeights(1), 384);
            assertLt(s.revealedWeights(1), 1408);
            assertEq(s.revealedWeights(0), p.uint64At(0));
            assertEq(s.revealedWeights(1), p.uint64At(1));
            assertEq(s.revealedThresholds(0), T_1);
            assertEq(s.revealedThresholds(1), T_2);
            assertEq(s.revealedThresholds(2), T_3);
            seen[n] = s.revealedWeights(0);
            if (seen[n] != seen[0]) varied = true;
            vm.warp(T0);
        }
        assertTrue(varied);
    }

    /// @dev Many draws of the real _drawWeights: every one is in range, and each weight reaches both the lowest and the
    /// highest quarter of its range, so a narrower range or a shifted base fails.
    function test_weightDrawsCoverTheRanges() public {
        DrawWeightsSeason s = new DrawWeightsSeason(address(token), S, E, L, POOL, MAX_ACC, MAX_P);
        uint64[2] memory lo = [type(uint64).max, type(uint64).max];
        uint64[2] memory hi;
        for (uint256 n; n < 40; ++n) {
            (euint64 wF, euint64 wL) = s.draw();
            uint64[2] memory w = [decryptPublic(wF), decryptPublic(wL)];
            for (uint256 i; i < 2; ++i) {
                if (w[i] < lo[i]) lo[i] = w[i];
                if (w[i] > hi[i]) hi[i] = w[i];
            }
        }
        assertGe(lo[0], 256);
        assertLt(lo[0], 256 + 128);
        assertGe(hi[0], 768 - 128);
        assertLt(hi[0], 768);
        assertGe(lo[1], 384);
        assertLt(lo[1], 384 + 256);
        assertGe(hi[1], 1408 - 256);
        assertLt(hi[1], 1408);
    }

    function test_rewardsSumToPoolAndPayoutsConserve() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 333e6, 111e6);
        _dep(season, bob, 211e6, 211e6);
        _dep(season, carol, 97e6);
        vm.warp(S + 1 days + 12 hours);
        _wd(season, carol, 50e6);
        _refresh(season, alice);
        _reveal(season);
        assertTrue(season.rewardsEnabled());
        _claim(season, alice);
        _claim(season, bob);
        _claim(season, carol);
        uint256 sum = uint256(_reward(season, alice)) + _reward(season, bob) + _reward(season, carol);
        assertLe(sum, POOL);
        assertLt(POOL - sum, season.participantCount());
        assertEq(uint256(_tokBal(alice)) + _tokBal(bob) + _tokBal(carol), 3_000e6 + sum);
    }

    function test_fundingShortfallPaysPrincipalOnly() public {
        _setup(season);
        token.mint(op.addr, POOL - 1); // short by one base unit: the token moves 0
        vm.prank(op.addr);
        season.fundPool();
        vm.warp(S);
        _dep(season, alice, 100e6, 30e6);
        _reveal(season);
        assertEq(season.fundedClear(), 0);
        assertFalse(season.rewardsEnabled());
        _claim(season, alice);
        assertEq(_reward(season, alice), 0);
        assertEq(_tokBal(alice), 1_000e6);
    }

    function test_zeroTotalGivesNoRewardAndReturnsPrincipal() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 0, 100e6); // nothing received, nothing locked
        _dep(season, bob, 100e6);
        _wd(season, bob, 100e6);
        _reveal(season);
        assertEq(season.totalClear(), 0);
        assertFalse(season.rewardsEnabled());
        _claim(season, alice);
        _claim(season, bob);
        assertEq(_reward(season, alice), 0);
        assertEq(_tokBal(alice), 1_000e6);
        assertEq(_tokBal(bob), 1_000e6);
    }

    // ---- participant bound and rescue ----

    function test_maxParticipantsEnforced() public {
        SealedSeason s = _newSeasonWith(MAX_ACC, 2);
        _approve(s);
        _ready(s);
        vm.warp(S);
        _dep(s, alice, 10e6);
        _dep(s, bob, 10e6);
        (externalEuint64 h, externalEuint64 l, bytes memory p) = _enc(s, carol, 10e6, 0);
        vm.prank(carol.addr);
        vm.expectRevert(SealedSeason.ParticipantCapReached.selector);
        s.deposit(h, l, p);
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

    function test_emergencyWithdrawReturnsBothPartsOnceAndBlocksClaim() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6, 60e6);
        _dep(season, bob, 100e6);
        assertEq(_tokBal(alice), 900e6);

        vm.warp(E + 7 days);
        vm.prank(alice.addr);
        season.emergencyWithdraw();
        assertTrue(season.claimed(alice.addr));
        assertEq(_tokBal(alice), 1_000e6); // principal only, no reward
        assertEq(_flex(season, alice), 0);
        assertEq(_locked(season, alice), 0);

        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.AlreadyClaimed.selector);
        season.emergencyWithdraw();

        // no reveal can follow a rescue: the window closed at end + RESCUE_DELAY
        _finalizeAll(season);
        vm.expectRevert(SealedSeason.RevealClosed.selector);
        season.requestReveal();
    }

    function test_submitRevealAfterDeadlineReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6, 60e6);
        (bytes memory clear, bytes memory proof) = _prepReveal(season);
        vm.warp(E + 7 days);
        vm.expectRevert(SealedSeason.RevealClosed.selector);
        season.submitReveal(clear, proof);
    }

    function test_revealOneSecondBeforeDeadlineSucceeds() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6, 60e6);
        (bytes memory clear, bytes memory proof) = _prepReveal(season);
        vm.warp(E + 7 days - 1);
        season.submitReveal(clear, proof);
        assertTrue(season.revealed());
    }

    // ---- pool recovery ----

    function _recover(SealedSeason s) internal {
        vm.prank(op.addr);
        s.recoverPool();
    }

    function _expectNotRecoverable(SealedSeason s) internal {
        vm.prank(op.addr);
        vm.expectRevert(SealedSeason.PoolNotRecoverable.selector);
        s.recoverPool();
    }

    function test_recoverPoolAfterMissedRevealLeavesPrincipal() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6, 60e6);
        vm.warp(E + 7 days - 1);
        _expectNotRecoverable(season);
        vm.warp(E + 7 days);
        _recover(season);
        assertEq(_tokBal(op), POOL);
        _expectNotRecoverable(season); // once
        assertEq(_tokBal(op), POOL);
        vm.prank(alice.addr);
        season.emergencyWithdraw();
        assertEq(_tokBal(alice), 1_000e6);
    }

    function test_recoverPoolByNonOperatorReverts() public {
        _ready(season);
        vm.warp(E + 7 days);
        vm.prank(alice.addr);
        vm.expectRevert(SealedSeason.NotOperator.selector);
        season.recoverPool();
    }

    function test_recoverPoolWhenRewardsDisabled() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6);
        _wd(season, alice, 100e6); // zero total: rewards disabled
        _reveal(season);
        _recover(season);
        assertEq(_tokBal(op), POOL);
    }

    function test_recoverPoolWhenRewardsEnabledReverts() public {
        _ready(season);
        vm.warp(S);
        _dep(season, alice, 100e6, 60e6);
        _reveal(season);
        _expectNotRecoverable(season);
        vm.warp(E + 30 days);
        _expectNotRecoverable(season);
    }

    function test_recoverPoolBeforeFundingReverts() public {
        _setup(season);
        vm.warp(E + 7 days);
        _expectNotRecoverable(season);
    }

    // ---- weight-probing: indistinguishability and monotone transcripts ----

    /// Parameters (epochLen 1024 s, 4 epochs, pool 1_000_000, thresholds 8_000 / 16_000 / 25_000). Weights
    /// W = (300,500) and W' = (300,504) differ only in wL. The attacker deposits 10 flexible and 10 locked at start
    /// and refreshes mid-epoch, so acc >> 10 = 5, 15, 25, 35 per part and P = (wF + wL) * (10e + 5):
    ///   W : 4000  12000  20000  28000
    ///   W': 4020  12060  20100  28140
    /// No threshold lies inside [P, P'] of any epoch, so the tiers are 0,1,2,3 under both. Honest bob locks 30 at
    /// epoch 2 and never refreshes. Final points differ in their shares, so the attacker's payout depends on wL.
    function _runAttacker(FixedWeightSeason s, uint8[4] memory tiers) internal returns (uint64 payout) {
        _approve(s);
        _setup(s, 8_000, 16_000, 25_000);
        _fund(s);
        for (uint256 e; e < 4; ++e) {
            vm.warp(S + e * 1024);
            if (e == 0) _dep(s, alice, 20, 10);
            if (e == 2) _dep(s, bob, 30, 30);
            vm.warp(S + e * 1024 + 512);
            _refresh(s, alice);
            tiers[e] = decrypt(s.tierHandle(alice.addr), address(s), alice.key);
        }
        _reveal(s);
        _claim(s, alice);
        payout = _reward(s, alice);
    }

    function test_indistinguishableWeights() public {
        FixedWeightSeason a = _newFixed(1024, 1_000_000, [uint64(300), 500]);
        FixedWeightSeason b = _newFixed(1024, 1_000_000, [uint64(300), 504]);
        uint8[4] memory ta;
        uint8[4] memory tb;
        uint64 payA = _runAttacker(a, ta);
        vm.warp(T0);
        uint64 payB = _runAttacker(b, tb);
        for (uint256 e; e < 4; ++e) {
            assertEq(ta[e], e);
            assertEq(tb[e], e);
        }
        assertNotEq(payA, payB);
        assertEq(a.revealedWeights(1), 500);
        assertEq(b.revealedWeights(1), 504);
    }

    /// @dev acc only grows, so a tier never falls, whatever the deposits, withdrawals and lock requests.
    function testFuzz_transcriptMonotone(uint16[4] memory dep, uint16[4] memory lockReq, uint16[4] memory wdr) public {
        FixedWeightSeason s = _newFixed(1024, 1_000_000, [uint64(300), 500]);
        _approve(s);
        _setup(s, 10_000, 100_000, 400_000);
        _fund(s);
        uint8 prev;
        for (uint256 e; e < 4; ++e) {
            vm.warp(S + e * 1024 + 512);
            _dep(s, alice, uint64(dep[e] % 1000), uint64(lockReq[e] % 1100));
            _wd(s, alice, uint64(wdr[e] % 1100));
            _refresh(s, alice);
            uint8 t = decrypt(s.tierHandle(alice.addr), address(s), alice.key);
            assertGe(t, prev, "tier fell");
            prev = t;
        }
    }
}
