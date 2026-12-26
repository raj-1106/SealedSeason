// SPDX-License-Identifier: BSD-3-Clause-Clear
pragma solidity ^0.8.27;

import {FHE, euint64, euint128, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaBscConfig} from "@fhevm/solidity/config/ZamaConfig.sol";
import {IERC7984} from "@openzeppelin/confidential-contracts/interfaces/IERC7984.sol";

/// @notice Confidential incentive vault over an ERC-7984 token. Users deposit encrypted amounts and split each deposit
/// into a flexible part (withdrawable during the season) and a locked part (held until claim). Rewards from a
/// pre-funded pool are split by points P = wF * (min(accF, maxAcc) >> 10) + wL * (min(accL, maxAcc) >> 10), where the
/// weights w stay encrypted until the season is over. The operator never gets ACL on the weights, which are drawn
/// on-chain in public ranges: wF in [256,768), wL in [384,1408). Deposits open only once the KMS has proved that the
/// whole pool arrived. Unaudited.
/// @dev Units: `accF`, `accL` and `maxAcc` are token base units x seconds, accrued exactly on every touch
/// (acc += part * dt). The coarse unit of 1024 seconds is applied only at scoring, with a shift: accruing in coarse
/// units would either drop the remainder on each touch or, if it were carried up, give a full unit of credit for a
/// much shorter hold, which the same capital could collect again in other wallets.
/// Overflow: points are bounded by the constructor, which guarantees
/// maxParticipants * (max wF + max wL) * (maxAcc >> 10) < 2^64, so neither a user's points nor the total can
/// overflow. The raw acc is balance x seconds in uint64 and is not checked (the token's supply is uint64, so one part
/// can be large enough to wrap it). Wrapping reduces acc mod 2^64, which is never more than the true value, so it can
/// only lower that user's own points, and `min(acc, maxAcc)` still bounds them.
contract SealedSeason is ZamaBscConfig {
    IERC7984 public immutable token;
    address public immutable operator;
    uint64 public immutable start;
    uint64 public immutable end;
    uint64 public immutable pool;
    uint64 public immutable maxAcc;
    uint32 public immutable maxParticipants;
    uint64 public constant WF_BASE = 256;
    uint64 public constant WF_RANGE = 512;
    uint64 public constant WL_BASE = 384;
    uint64 public constant WL_RANGE = 1024;
    uint8 public constant ACC_SHIFT = 10;
    uint256 public constant RESCUE_DELAY = 7 days;

    bool public setupDone;
    bool public poolFunded;
    bool public fundingConfirmed;
    bool public revealRequested;
    bool public revealed;
    bool public rewardsEnabled;
    bool public poolRecovered;

    address[] public participants;
    uint256 public finalizedCount;

    mapping(address => bool) public isParticipant;
    mapping(address => bool) public finalized;
    mapping(address => bool) public claimed;

    mapping(address => uint64) private _last;
    mapping(address => euint64) private _flex;
    mapping(address => euint64) private _locked;
    mapping(address => euint64) private _accF;
    mapping(address => euint64) private _accL;
    mapping(address => euint64) private _points;
    mapping(address => euint64) private _reward;

    euint64[2] private _w;
    euint64 private _total;
    euint64 private _funded;

    uint64[2] public revealedWeights;
    uint64 public totalClear;

    event Setup();
    event PoolFunded();
    event FundingConfirmed();
    event FundingRejected(uint64 amount);
    event Deposited(address indexed user);
    event Withdrawn(address indexed user);
    event Finalized(address indexed user);
    event RevealRequested();
    event Revealed(uint64[2] weights, uint64 total);
    event Claimed(address indexed user);
    event EmergencyWithdrawn(address indexed user);
    event PoolRecovered();

    error BadConfig();
    error NotOperator();
    error AlreadySetup();
    error NotSetup();
    error AlreadyFunded();
    error NotFunded();
    error AlreadyConfirmed();
    error NotReady();
    error OutsideWindow();
    error NotEnded();
    error NotParticipant();
    error NotAllFinalized();
    error AlreadyRequested();
    error NotRequested();
    error AlreadyRevealed();
    error NotRevealed();
    error AlreadyClaimed();
    error ParticipantCapReached();
    error RescueNotOpen();
    error RevealClosed();
    error PoolNotRecoverable();

    modifier onlyOperator() {
        if (msg.sender != operator) revert NotOperator();
        _;
    }

    modifier beforeStart() {
        if (block.timestamp >= start) revert OutsideWindow();
        _;
    }

    modifier inWindow() {
        if (block.timestamp < start || block.timestamp >= end) revert OutsideWindow();
        _;
    }

    modifier onlyParticipant() {
        if (!isParticipant[msg.sender]) revert NotParticipant();
        _;
    }

    constructor(
        address token_,
        uint64 start_,
        uint64 end_,
        uint64 pool_,
        uint64 maxAcc_,
        uint32 maxParticipants_
    ) {
        if (token_ == address(0) || start_ >= end_ || pool_ == 0 || maxAcc_ >> ACC_SHIFT == 0) {
            revert BadConfig();
        }
        // largest wF plus largest wL, times the largest scored term: the most points one user can hold
        uint256 perUserMax = uint256(WF_BASE + WF_RANGE - 1 + WL_BASE + WL_RANGE - 1) * (maxAcc_ >> ACC_SHIFT);
        if (maxParticipants_ == 0 || uint256(maxParticipants_) * perUserMax >= 2 ** 64) revert BadConfig();
        token = IERC7984(token_);
        operator = msg.sender;
        start = start_;
        end = end_;
        pool = pool_;
        maxAcc = maxAcc_;
        maxParticipants = maxParticipants_;
    }

    // ---- operator ----

    /// @notice Draw the weights. Once, before the season starts.
    function setup() external onlyOperator beforeStart {
        if (setupDone) revert AlreadySetup();
        setupDone = true;

        euint64[2] memory w = _drawWeights();
        for (uint256 i; i < 2; ++i) {
            FHE.allowThis(w[i]);
            _w[i] = w[i];
        }
        euint64 total = FHE.asEuint64(0);
        FHE.allowThis(total);
        _total = total;
        emit Setup();
    }

    /// @dev [wF, wL]. Never allowed to anyone but this contract. Overridden in tests only.
    function _drawWeights() internal virtual returns (euint64[2] memory w) {
        w[0] = FHE.add(FHE.randEuint64(WF_RANGE), WF_BASE);
        w[1] = FHE.add(FHE.randEuint64(WL_RANGE), WL_BASE);
    }

    /// @notice Pull `pool` from the operator and make the amount received publicly decryptable, for confirmFunding.
    /// The operator must have called token.setOperator(this, until).
    function fundPool() external onlyOperator beforeStart {
        if (!setupDone) revert NotSetup();
        if (poolFunded) revert AlreadyFunded();
        poolFunded = true;

        euint64 amt = FHE.asEuint64(pool);
        FHE.allowTransient(amt, address(token));
        euint64 f = token.confidentialTransferFrom(operator, address(this), amt);
        FHE.allowThis(f);
        _funded = f;
        FHE.makePubliclyDecryptable(f);
        emit PoolFunded();
    }

    /// @notice Publish the KMS-signed cleartext of `fundedHandle()`. Anyone may call, before `end`. The full pool opens
    /// deposits. Anything else means the operator was short: the funding is rejected and fundPool can be called again
    /// before `start`. From `end` on, an unconfirmed season stays unconfirmed.
    /// @dev Assumes a plain ERC-7984 token, which moves all or nothing, so a rejected funding moved 0.
    /// Replay: a proof is bound to one handle. A new attempt gets a new handle, even in the same block, because the
    /// token derives the amount moved from the operator's balance handle, which every transfer replaces. So a rejected
    /// proof cannot act on a later attempt. Equal handles would also mean the same computation and the same value.
    function confirmFunding(bytes calldata cleartexts, bytes calldata proof) external {
        if (!poolFunded) revert NotFunded();
        if (fundingConfirmed) revert AlreadyConfirmed();
        if (block.timestamp >= end) revert OutsideWindow();
        bytes32[] memory hs = new bytes32[](1);
        hs[0] = euint64.unwrap(_funded);
        FHE.checkSignatures(hs, cleartexts, proof);

        uint64 amount = abi.decode(cleartexts, (uint64));
        if (amount == pool) {
            fundingConfirmed = true;
            emit FundingConfirmed();
        } else {
            poolFunded = false;
            emit FundingRejected(amount);
        }
    }

    /// @notice Return the pool to the operator once it can never be paid out: the reveal disabled rewards, no reveal
    /// was submitted before end + RESCUE_DELAY, or the funding was still unconfirmed at `end` (no deposit was ever
    /// possible). Moves only what fundPool pulled, so principal is never touched. Once.
    function recoverPool() external onlyOperator {
        bool dead = revealed
            ? !rewardsEnabled
            : block.timestamp >= uint256(end) + (fundingConfirmed ? RESCUE_DELAY : 0);
        if (!poolFunded || poolRecovered || !dead) revert PoolNotRecoverable();
        poolRecovered = true;

        FHE.allowTransient(_funded, address(token));
        token.confidentialTransfer(operator, _funded);
        emit PoolRecovered();
    }

    // ---- user ----

    /// @notice Deposit an encrypted amount and ask for `lockedRequest` of it to be locked until claim. `proof` covers
    /// both inputs, in that order. The locked part is min(lockedRequest, amount received), the rest is flexible.
    /// The caller must have called token.setOperator(this, until).
    function deposit(externalEuint64 amount, externalEuint64 lockedRequest, bytes calldata proof) external inWindow {
        if (!setupDone || !fundingConfirmed) revert NotReady();
        euint64 x = FHE.fromExternal(amount, proof);
        euint64 want = FHE.fromExternal(lockedRequest, proof);

        if (!isParticipant[msg.sender]) {
            if (participants.length >= maxParticipants) revert ParticipantCapReached();
            isParticipant[msg.sender] = true;
            participants.push(msg.sender);
            _last[msg.sender] = uint64(block.timestamp);
            euint64 zero = FHE.asEuint64(0);
            _store(_flex, msg.sender, zero);
            _store(_locked, msg.sender, zero);
            _store(_accF, msg.sender, zero);
            _store(_accL, msg.sender, zero);
        } else {
            _accrue(msg.sender);
        }

        FHE.allowTransient(x, address(token));
        euint64 got = token.confidentialTransferFrom(msg.sender, address(this), x);
        euint64 lockAmt = FHE.min(want, got);
        _store(_locked, msg.sender, FHE.add(_locked[msg.sender], lockAmt));
        _store(_flex, msg.sender, FHE.add(_flex[msg.sender], FHE.sub(got, lockAmt)));
        emit Deposited(msg.sender);
    }

    /// @notice Withdraw up to `amount` from the flexible part; larger requests clamp to it. The locked part stays.
    function withdraw(externalEuint64 amount, bytes calldata proof) external inWindow onlyParticipant {
        euint64 x = FHE.fromExternal(amount, proof);
        _accrue(msg.sender);
        euint64 flex = _flex[msg.sender];
        euint64 y = FHE.select(FHE.le(x, flex), x, flex);
        _store(_flex, msg.sender, FHE.sub(flex, y));

        FHE.allowTransient(y, address(token));
        token.confidentialTransfer(msg.sender, y);
        emit Withdrawn(msg.sender);
    }

    /// @notice After the season, compute final points for `users`. Anyone may call. Skips non-participants and
    /// users already finalized, so finalizedCount cannot exceed the participant count.
    function finalize(address[] calldata users) external {
        if (block.timestamp < end) revert NotEnded();
        euint64 total = _total;
        for (uint256 i; i < users.length; ++i) {
            address u = users[i];
            if (!isParticipant[u] || finalized[u]) continue;
            finalized[u] = true;
            finalizedCount += 1;
            _accrue(u);
            euint64 p = _score(u);
            FHE.allowThis(p);
            _points[u] = p;
            total = FHE.add(total, p);
            emit Finalized(u);
        }
        FHE.allowThis(total);
        _total = total;
    }

    /// @notice Once, after every participant is finalized. Makes the weights and the total publicly decryptable.
    function requestReveal() external {
        if (block.timestamp < end) revert NotEnded();
        if (block.timestamp >= uint256(end) + RESCUE_DELAY) revert RevealClosed();
        if (!fundingConfirmed || finalizedCount != participants.length) revert NotAllFinalized();
        if (revealRequested) revert AlreadyRequested();
        revealRequested = true;
        bytes32[] memory hs = revealHandles();
        for (uint256 i; i < hs.length; ++i) {
            FHE.makePubliclyDecryptable(euint64.wrap(hs[i]));
        }
        emit RevealRequested();
    }

    /// @notice Handles in reveal order: wF,wL,total.
    function revealHandles() public view returns (bytes32[] memory hs) {
        hs = new bytes32[](3);
        for (uint256 i; i < 2; ++i) {
            hs[i] = euint64.unwrap(_w[i]);
        }
        hs[2] = euint64.unwrap(_total);
    }

    /// @notice Publish the KMS-signed cleartexts of `revealHandles()`. Once, and only before end + RESCUE_DELAY, so a
    /// reveal can never follow an emergency withdrawal.
    function submitReveal(bytes calldata cleartexts, bytes calldata proof) external {
        if (!revealRequested) revert NotRequested();
        if (revealed) revert AlreadyRevealed();
        if (block.timestamp >= uint256(end) + RESCUE_DELAY) revert RevealClosed();
        FHE.checkSignatures(revealHandles(), cleartexts, proof);
        revealed = true;

        uint64[3] memory v = abi.decode(cleartexts, (uint64[3]));
        for (uint256 i; i < 2; ++i) {
            revealedWeights[i] = v[i];
        }
        totalClear = v[2];

        rewardsEnabled = totalClear > 0;
        emit Revealed(revealedWeights, totalClear);
    }

    /// @notice Return both parts of the principal and, if rewards are enabled, floor(P * pool / total).
    function claim() external onlyParticipant {
        if (!revealed) revert NotRevealed();
        if (claimed[msg.sender]) revert AlreadyClaimed();
        claimed[msg.sender] = true;

        euint64 reward;
        if (rewardsEnabled) {
            euint128 num = FHE.mul(FHE.asEuint128(_points[msg.sender]), uint128(pool));
            reward = FHE.asEuint64(FHE.div(num, uint128(totalClear)));
        } else {
            reward = FHE.asEuint64(0);
        }
        FHE.allowThis(reward);
        FHE.allow(reward, msg.sender);
        _reward[msg.sender] = reward;

        euint64 payout = FHE.add(reward, _takePrincipal(msg.sender));
        FHE.allowTransient(payout, address(token));
        token.confidentialTransfer(msg.sender, payout);
        emit Claimed(msg.sender);
    }

    /// @notice Escape hatch if the reveal never happens: from end + RESCUE_DELAY, a participant who has not claimed
    /// gets both parts of their principal back and forfeits the reward. Reverts once the reveal is submitted (use `claim`).
    function emergencyWithdraw() external onlyParticipant {
        if (revealed) revert AlreadyRevealed();
        if (block.timestamp < uint256(end) + RESCUE_DELAY) revert RescueNotOpen();
        if (claimed[msg.sender]) revert AlreadyClaimed();
        claimed[msg.sender] = true;

        euint64 principal = _takePrincipal(msg.sender);
        FHE.allowTransient(principal, address(token));
        token.confidentialTransfer(msg.sender, principal);
        emit EmergencyWithdrawn(msg.sender);
    }

    // ---- views ----

    function participantCount() external view returns (uint256) {
        return participants.length;
    }

    function flexHandle(address u) external view returns (euint64) {
        return _flex[u];
    }

    function lockedHandle(address u) external view returns (euint64) {
        return _locked[u];
    }

    function accFHandle(address u) external view returns (euint64) {
        return _accF[u];
    }

    function accLHandle(address u) external view returns (euint64) {
        return _accL[u];
    }

    function pointsHandle(address u) external view returns (euint64) {
        return _points[u];
    }

    function rewardHandle(address u) external view returns (euint64) {
        return _reward[u];
    }

    function weightHandle(uint256 i) external view returns (euint64) {
        return _w[i];
    }

    function fundedHandle() external view returns (euint64) {
        return _funded;
    }

    function totalHandle() external view returns (euint64) {
        return _total;
    }

    // ---- internal ----

    /// @dev acc += part * dt up to min(now, end), for both parts.
    function _accrue(address u) internal {
        uint64 nowT = uint64(block.timestamp < end ? block.timestamp : end);
        uint64 dt = nowT - _last[u];
        if (dt == 0) return;
        _last[u] = nowT;
        _store(_accF, u, FHE.add(_accF[u], FHE.mul(_flex[u], dt)));
        _store(_accL, u, FHE.add(_accL[u], FHE.mul(_locked[u], dt)));
    }

    /// @dev Handles are granted to this contract and the user on every update.
    function _store(mapping(address => euint64) storage m, address u, euint64 v) internal {
        FHE.allowThis(v);
        FHE.allow(v, u);
        m[u] = v;
    }

    /// @dev Zeroes both parts and returns their sum.
    function _takePrincipal(address u) internal returns (euint64 principal) {
        principal = FHE.add(_flex[u], _locked[u]);
        euint64 zero = FHE.asEuint64(0);
        _store(_flex, u, zero);
        _store(_locked, u, zero);
    }

    function _score(address u) internal returns (euint64) {
        euint64 f = FHE.shr(FHE.min(_accF[u], maxAcc), ACC_SHIFT);
        euint64 l = FHE.shr(FHE.min(_accL[u], maxAcc), ACC_SHIFT);
        return FHE.add(FHE.mul(_w[0], f), FHE.mul(_w[1], l));
    }
}
